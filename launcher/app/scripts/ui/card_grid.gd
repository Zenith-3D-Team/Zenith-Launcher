extends ScrollContainer
## A grid of cards (item.gd) of one size, for lists of any length: only those in sight are there. The arrow keys, Page Up,
## Page Down, Home and End choose another one; at the grid's edge they lead out of it as everywhere else.

signal chose(index: int)
signal moved  # other cards are in sight

const Item := preload("res://scripts/ui/item.gd")

const LEAST := 160.0  # px a card is wide
const GAP := 7.0

var chosen := -1
var _make: Callable  # index -> its Item
var _count := 0
var _room := Control.new()
var _cards := {}  # index -> its Item
var _group := ButtonGroup.new()
var _across := 1
var _size := Vector2(LEAST, 150)  # as high as the highest needs, once that is known


func _init(make: Callable) -> void:
	_make = make
	horizontal_scroll_mode = SCROLL_MODE_DISABLED
	size_flags_horizontal = SIZE_EXPAND_FILL
	size_flags_vertical = SIZE_EXPAND_FILL
	_room.size_flags_horizontal = SIZE_EXPAND_FILL
	_room.mouse_filter = MOUSE_FILTER_PASS
	add_child(_room)
	_room.resized.connect(_place)
	resized.connect(_place)
	get_v_scroll_bar().value_changed.connect(func(_v: float) -> void: _show_cards())


## Another list, with this one of it chosen. The keyboard stays in the grid when it was there.
func fill(count: int, choose_this: int) -> void:
	var had := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	var ring := had != null and had.has_focus(true)
	var here := had != null and _room.is_ancestor_of(had)
	for c: Item in _cards.values():
		_room.remove_child(c)
		c.queue_free()
	_cards.clear()
	_count = count
	chosen = clampi(choose_this, -1, count - 1)
	_place()
	if chosen >= 0:
		_to_sight(chosen)
		_show_cards()
		if here and card(chosen) != null:
			card(chosen).grab_focus(not ring)


func card(i: int) -> Item:
	return _cards.get(i)


## The cards in sight, or nearly.
func in_sight() -> Array:
	var step := _size.y + GAP
	var from := maxi(0, int(scroll_vertical / step)) * _across
	return range(from, mini(_count, (int((scroll_vertical + size.y) / step) + 1) * _across))


func choose(i: int) -> void:
	if i < 0 or i >= _count:
		return
	var other := i != chosen
	chosen = i
	_to_sight(i)
	_show_cards()
	card(i).button_pressed = true
	if other:
		chose.emit(i)


func _place() -> void:
	if not is_inside_tree() or _count == 0:
		_room.custom_minimum_size.y = 0
		return
	var wide := _room.size.x - 8.0  # beside the scroll bar
	_across = maxi(1, int((wide + GAP) / (LEAST + GAP)))
	_size.x = floorf((wide - GAP * (_across - 1)) / _across)
	var high := ceili(_count / float(_across)) * (_size.y + GAP) - GAP
	if _room.custom_minimum_size.y != high:
		_room.custom_minimum_size.y = high
		# Else Godot can go on with the length of the list before, and leaves a scroll bar beside a short one.
		update_minimum_size()
		get_combined_minimum_size()
		queue_sort()
	_show_cards()


func _grow(high: float) -> void:
	if high <= _size.y:
		return
	_size.y = high
	_place()
	if chosen >= 0:
		_to_sight(chosen)


func _at(i: int) -> Rect2:
	return Rect2(Vector2(i % _across, i / _across) * (_size + Vector2(GAP, GAP)), _size)


func _show_cards() -> void:
	var now := in_sight()
	for i: int in _cards.keys():
		var c: Item = _cards[i]
		if not now.has(i) and not c.has_focus():
			_cards.erase(i)
			_room.remove_child(c)
			c.queue_free()
	for i: int in now:
		if not _cards.has(i):
			var c: Item = _make.call(i)
			c.toggle_mode = true
			c.button_group = _group
			c.set_pressed_no_signal(i == chosen)
			c.pressed.connect(choose.bind(i))
			c.gui_input.connect(_on_input.bind(i))
			c.focus_entered.connect(func() -> void:
				if c.has_focus(true):  # by the keyboard: under the mouse it mustn't move before the button is let go
					_to_sight(i))
			c.minimum_size_changed.connect(func() -> void: _grow(c.get_combined_minimum_size().y))
			_cards[i] = c
			_room.add_child(c)
	for i: int in _cards:
		var r := _at(i)
		(_cards[i] as Item).position = r.position
		(_cards[i] as Item).size = r.size
	moved.emit()


func _to_sight(i: int) -> void:
	var r := _at(i)
	if r.position.y < scroll_vertical:
		scroll_vertical = int(r.position.y)
	elif r.end.y > scroll_vertical + size.y:
		# The bar learns of a new list's length only when the containers are next sorted.
		get_v_scroll_bar().max_value = maxf(get_v_scroll_bar().max_value, _room.custom_minimum_size.y)
		scroll_vertical = ceili(r.end.y - size.y)


func _on_input(event: InputEvent, i: int) -> void:
	var page := maxi(1, int(size.y / (_size.y + GAP))) * _across
	var to := i
	if event.is_action_pressed("ui_left", true) and i % _across > 0:
		to = i - 1
	elif event.is_action_pressed("ui_right", true) and i % _across < _across - 1:
		to = i + 1
	elif event.is_action_pressed("ui_up", true):
		to = i - _across
	elif event.is_action_pressed("ui_down", true):
		to = mini(i + _across, _count - 1) if i / _across < (_count - 1) / _across else i
	elif event.is_action_pressed("ui_page_up", true):
		to = maxi(i % _across, i - page)
	elif event.is_action_pressed("ui_page_down", true):
		to = mini(_count - 1, i + page)
	elif event.is_action_pressed("ui_home", true):
		to = 0
	elif event.is_action_pressed("ui_end", true):
		to = _count - 1
	if to == i or to < 0 or to >= _count:
		return
	card(i).accept_event()
	choose(to)
	card(to).grab_focus()
