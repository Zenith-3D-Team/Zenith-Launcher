extends ScrollContainer
## The worlds, the saves of those that are open under them, and headings: a list of any length, of which only what is in
## sight is there. Filled again it stays where it was: what has the keyboard, or else what is chosen or on top, keeps its
## place on the screen, also when a world has taken the place of its saves.
##
## An entry is {kind: "heading", "world" or "save", key, title, about}, a world's and a save's also with {world: one of
## core/worlds.gd group(), save: the one that is meant by it}, a world's with {open, packs: those it has got to} too, a save's with {place: where it lies, or ""}.

signal pressed(entry: Dictionary)
signal turned(entry: Dictionary, open: bool)

const Ui := preload("res://scripts/ui/ui.gd")
const Card := preload("res://scripts/ui/world_card.gd")

const GAP := 6.0
const INSET := 24.0  # px a save stands in under its world
const BAR := 8.0  # px beside the scroll bar

var picture_of: Callable  # a save's path -> its small picture, or null
var entries: Array = []
var _chosen := ""  # a save's path
var _at := PackedFloat32Array()  # where each begins, and the end
var _high := {"world": 60.0, "save": 34.0, "placed": 50.0, "heading": 32.0}  # as high as the highest, once that is known
var _measured := false  # with this theme
var _cards := {}  # the number of an entry -> its control
var _room := Control.new()


func _init() -> void:
	horizontal_scroll_mode = SCROLL_MODE_DISABLED
	size_flags_horizontal = SIZE_EXPAND_FILL
	size_flags_vertical = SIZE_EXPAND_FILL
	_room.size_flags_horizontal = SIZE_EXPAND_FILL
	_room.mouse_filter = MOUSE_FILTER_PASS
	add_child(_room)
	_room.resized.connect(_place)
	resized.connect(_place)
	get_v_scroll_bar().value_changed.connect(func(_v: float) -> void: _show_cards())


## `chosen`: a save's path; one of the entries means it. `reveal`: the key of a world that was just opened.
func fill(all: Array, chosen: String, reveal := "") -> void:
	var had := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	var here := had != null and _room.is_ancestor_of(had)
	var ring := here and had.has_focus(true)
	var on := _number_of(had) if here else -1
	var hold := -1
	var now := in_sight()
	for i: int in [on, index_of(_chosen)] + now:
		if hold < 0 and now.has(i) and entries[i]["kind"] != "heading":
			hold = i
	var was: Dictionary = entries[hold] if hold >= 0 else {}
	var focus: Dictionary = entries[on] if on >= 0 else {}
	var off := _at[hold] - scroll_vertical if hold >= 0 else 0.0
	var top := scroll_vertical == 0
	for c: Control in _cards.values():
		_room.remove_child(c)
		c.queue_free()
	_cards.clear()
	entries = all
	_chosen = chosen
	_learn()
	_place()
	if not top and not was.is_empty() and _same(was) >= 0:
		_scroll_to(_at[_same(was)] - off)
	elif top:
		_scroll_to(0)
	if reveal != "":
		_reveal(reveal)
	var to := _same(focus) if here else -1
	if here and to < 0:
		to = index_of(_chosen)
	if to >= 0:
		_to_sight(to)
	_show_cards()
	if to >= 0 and get_viewport().gui_get_focus_owner() == null:
		(_cards[to] as Control).grab_focus(not ring)


## The entry that means this save, or -1.
func index_of(path: String) -> int:
	for i in entries.size():
		var e: Dictionary = entries[i]
		if e["kind"] != "heading" and e["save"]["path"] == path and not e.get("open", false):
			return i
	return -1


## What stands now where `old` stood: the same one, else its world.
func _same(old: Dictionary) -> int:
	var path := str(old["save"]["path"])
	var in_world := -1
	for i in entries.size():
		var e: Dictionary = entries[i]
		if e["kind"] == "heading":
			continue
		if e["key"] == old["key"]:
			return i
		if in_world < 0 and e["kind"] == "world" and (e["world"]["id"] == old["world"]["id"] or (e["world"]["saves"] as Array).any(func(s: Dictionary) -> bool: return s["path"] == path)):
			in_world = i
	return in_world


## Another save is chosen, and the list is the same.
func mark(path: String) -> void:
	_chosen = path
	for i: int in _cards:
		if _cards[i] is Button:
			(_cards[i] as Button).set_pressed_no_signal(i == index_of(path))


func to_sight(path: String) -> void:
	if index_of(path) >= 0:
		_to_sight(index_of(path))


func card_of(path: String) -> Control:
	return _cards.get(index_of(path))


## The controls there are now, from the top.
func cards() -> Array:
	var numbers := _cards.keys()
	numbers.sort()
	return numbers.map(func(i: int) -> Control: return _cards[i])


func picture_came(path: String) -> void:
	for i: int in _cards:
		if entries[i]["kind"] == "world" and entries[i]["save"]["picture"] == path:
			(_cards[i] as Card).show_picture(picture_of.call(path))


func in_sight() -> Array:
	if entries.is_empty() or _at.size() <= entries.size():
		return []
	var from := maxi(0, _at.bsearch(scroll_vertical, false) - 1)
	return range(from, mini(entries.size(), _at.bsearch(scroll_vertical + size.y)))


# --- where they stand --------------------------------------------------------------------------------------------------

func _place() -> void:
	if not is_inside_tree():
		return
	_at.resize(entries.size() + 1)
	var y := 0.0
	for i in entries.size():
		_at[i] = y
		y += float(_high[_look(entries[i])]) + GAP
	_at[entries.size()] = y
	if _room.custom_minimum_size.y != maxf(0.0, y - GAP):
		_room.custom_minimum_size.y = maxf(0.0, y - GAP)
		# Else Godot can go on with the length of the list before, and leaves a scroll bar beside a short one.
		update_minimum_size()
		get_combined_minimum_size()
		queue_sort()
	_show_cards()


func _show_cards() -> void:
	var now := in_sight()
	for i: int in _cards.keys():
		var c: Control = _cards[i]
		if not now.has(i) and not c.has_focus():
			_cards.erase(i)
			_room.remove_child(c)
			c.queue_free()
	var higher := false
	for i: int in now:
		if not _cards.has(i):
			var c := _make(i)
			_cards[i] = c
			_put(c)
			higher = _measure(i, c) or higher
			c.minimum_size_changed.connect(func() -> void:
				if _measure(i, c):
					_place())
	if higher:
		_place()
		return
	for i: int in _cards:
		var c: Control = _cards[i]
		var left := INSET if entries[i]["kind"] == "save" else 0.0
		c.position = Vector2(left, _at[i])
		c.size = Vector2(_room.size.x - BAR - left, _high[_look(entries[i])])


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED:
		_measured = false


## How high each kind is with this theme, before anything is put in its place by it.
func _learn() -> void:
	if _measured or not is_inside_tree():
		return
	_measured = true
	var save := Card.row("X", "x", Callable())
	var world: Card = Card.new("X", "x")
	world.with_picture(null)
	var some := {"save": save, "placed": Card.new("X", "x"), "world": world, "heading": _heading("X")}
	for kind: String in some:
		var c: Control = some[kind]
		_put(c)
		_high[kind] = ceilf(c.get_combined_minimum_size().y)
		_room.remove_child(c)
		c.free()


## In the tree a card's words have their theme a moment after the card itself: only then it knows how high it is.
func _put(c: Control) -> void:
	_room.add_child(c)
	if c is Card:
		(c as Card).call("_fit")


static func _heading(text: String) -> Label:
	var head := Ui.heading(text, Ui.BODY)
	head.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	var room := StyleBoxEmpty.new()  # in line with the rows' text
	room.content_margin_left = 2
	room.content_margin_top = 4
	room.content_margin_bottom = 2
	head.add_theme_stylebox_override("normal", room)
	return head


## A save that says where it lies has a second line for it.
static func _look(entry: Dictionary) -> String:
	return "placed" if str(entry.get("place", "")) != "" else str(entry["kind"])


func _measure(i: int, c: Control) -> bool:
	var needs := c.get_combined_minimum_size().y
	if i >= entries.size() or needs <= float(_high[_look(entries[i])]):
		return false
	_high[_look(entries[i])] = needs
	return true


func _make(i: int) -> Control:
	var e: Dictionary = entries[i]
	if e["kind"] == "heading":
		return _heading(str(e["title"]))
	var press := func() -> void: pressed.emit(e)
	var c: Card
	if _look(e) == "placed":
		c = Card.new(str(e["title"]), "%s, %s" % [e["about"], e["place"]], press, str(e["save"]["path"]))
	elif e["kind"] == "save":
		c = Card.row(str(e["title"]), str(e["about"]), press, str(e["save"]["path"]))
	else:
		c = Card.new(str(e["title"]), str(e["about"]), press, str(e["save"]["path"]))
		var many: int = (e["world"]["saves"] as Array).size()
		if many > 1:
			c.can_open(e["open"], func() -> void: turned.emit(e, not e["open"]), "Close" if e["open"] else "Show all %d saves" % many)
			c.accessibility_name = "%s, %d saves, %s, %s" % [e["title"], many, "open" if e["open"] else "closed", str(e["about"]).get_slice(", ", 1)]
		if not (e.get("packs", []) as Array).is_empty():
			c.with_packs(e["packs"])
		c.with_picture(picture_of.call(e["save"]["picture"]))
	c.set_meta("focus_key", e["key"])
	c.set_pressed_no_signal(i == index_of(_chosen))
	c.gui_input.connect(_on_input.bind(i))
	c.focus_entered.connect(func() -> void:
		if c.has_focus(true):  # by the keyboard: under the mouse it mustn't move before the button is let go
			_to_sight(i))
	return c


func _scroll_to(y: float) -> void:
	# The bar learns of a new list's length only when the containers are next sorted.
	get_v_scroll_bar().max_value = maxf(size.y, _room.custom_minimum_size.y)
	scroll_vertical = int(y)


func _to_sight(i: int) -> void:
	if _at[i] < scroll_vertical:
		_scroll_to(_at[maxi(0, i - 1)] if i == 1 and entries[0]["kind"] == "heading" else _at[i])
	elif _at[i + 1] - GAP > scroll_vertical + size.y:
		_scroll_to(ceilf(_at[i + 1] - GAP - size.y))


## A world that was opened: as many of its saves as there is room for.
func _reveal(key: String) -> void:
	for i in entries.size():
		if entries[i]["key"] == key and entries[i]["kind"] == "world":
			var last := i
			while last + 1 < entries.size() and entries[last + 1]["kind"] == "save":
				last += 1
			_scroll_to(clampf(_at[last + 1] - GAP - size.y, scroll_vertical, maxf(scroll_vertical, _at[i])))


# --- the keyboard ------------------------------------------------------------------------------------------------------

func _number_of(c: Control) -> int:
	for i: int in _cards:
		if _cards[i] == c or (_cards[i] as Control).is_ancestor_of(c):
			return i
	return -1


func _on_input(event: InputEvent, i: int) -> void:
	if i >= entries.size() or not _cards.has(i):
		return
	var e: Dictionary = entries[i]
	var several: bool = e["kind"] == "world" and (e["world"]["saves"] as Array).size() > 1
	var to := -1
	if event.is_action_pressed("ui_right", true) and several and not e["open"]:
		(_cards[i] as Control).accept_event()
		turned.emit(e, true)
		return
	if event.is_action_pressed("ui_left", true) and several and e["open"]:
		(_cards[i] as Control).accept_event()
		turned.emit(e, false)
		return
	if event.is_action_pressed("ui_left", true) and e["kind"] == "save":
		to = i
		while entries[to]["kind"] == "save":
			to -= 1
	elif event.is_action_pressed("ui_up", true):
		to = _next(i, -1)
	elif event.is_action_pressed("ui_down", true):
		to = _next(i, 1)
	elif event.is_action_pressed("ui_page_up", true):
		to = _next(maxi(0, _at.bsearch(_at[i] - size.y)) - 1, 1)
	elif event.is_action_pressed("ui_page_down", true):
		to = _next(mini(entries.size(), _at.bsearch(_at[i] + size.y)), -1)
	elif event.is_action_pressed("ui_home", true):
		to = _next(-1, 1)
	elif event.is_action_pressed("ui_end", true):
		to = _next(entries.size(), -1)
	if to < 0 or to == i:
		return  # at an end the arrows lead out of the list, as everywhere else
	(_cards[i] as Control).accept_event()
	_to_sight(to)
	_show_cards()
	(_cards[to] as Control).grab_focus()


## The first after `i` that can be chosen, or -1.
func _next(i: int, step: int) -> int:
	i += step
	while i >= 0 and i < entries.size() and entries[i]["kind"] == "heading":
		i += step
	return i if i >= 0 and i < entries.size() else -1
