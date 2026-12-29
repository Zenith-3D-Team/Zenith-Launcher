extends Button
## One of a list that one chooses from: a card with a title, what is said under it in smaller print, and now and then a
## picture over both. ui.gd has its looks, the theme's "Item". A list of thousands is drawn by rows.gd instead.

const Ui := preload("res://scripts/ui/ui.gd")

const PICTURE := 117  # px high: a video's shape, as wide as the title under it

var title: Label
var under: Label = null
var _words: VBoxContainer
var _line: HBoxContainer = null  # `under` and what stands beside it
var _colours := {}  # what is coloured -> its colour while the card isn't chosen
var _on := false  # as they are coloured now


func _init(name_of := "", about := "", action := Callable(), tip := "") -> void:
	theme_type_variation = "Item"
	tooltip_text = tip
	accessibility_name = name_of if about == "" else "%s, %s" % [name_of, about]
	if action.is_valid():
		pressed.connect(action)
	title = Ui.title(name_of)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.max_lines_visible = 2
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_colours[title] = Ui.TEXT
	_words = Ui.column([title], 1)
	if about != "":
		under = Ui.label(about, Ui.SMALL, Ui.MUTED)
		under.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		under.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_colours[under] = Ui.MUTED
		_line = Ui.row([under], 5)
		_words.add_child(_line)
	for c: Control in [_words, title, _line]:
		if c != null:
			c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_words)
	_words.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_words.minimum_size_changed.connect(_fit)


## Its parts have their places before it is drawn: the theme is known once it is in the tree.
func _notification(what: int) -> void:
	if what == NOTIFICATION_ENTER_TREE or what == NOTIFICATION_THEME_CHANGED:
		_fit()
	elif what == NOTIFICATION_DRAW and _on != button_pressed:
		_on = button_pressed
		for c: Control in _colours:
			var color: Color = Ui.ON_MARK if _on else _colours[c]
			if c is Label:
				c.add_theme_color_override("font_color", color)
			else:
				c.modulate = color


func _fit() -> void:
	if not is_inside_tree():
		return
	var room := get_theme_stylebox("normal")
	_words.offset_left = room.get_margin(SIDE_LEFT)
	_words.offset_top = room.get_margin(SIDE_TOP)
	_words.offset_right = -room.get_margin(SIDE_RIGHT)
	_words.offset_bottom = -room.get_margin(SIDE_BOTTOM)
	custom_minimum_size.y = _words.get_combined_minimum_size().y + room.get_minimum_size().y


## What kind of thing it is, as one of our small pictures before the smaller print.
func kind(picture_name: String) -> void:
	var icon_of := Ui.icon(picture_name, 14, Ui.MUTED)
	icon_of.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_colours[icon_of] = Ui.MUTED
	_line.add_child(icon_of)
	_line.move_child(icon_of, 0)


## At the end of the smaller print, for instance Ui.badge().
func beside(what: Control) -> void:
	what.mouse_filter = Control.MOUSE_FILTER_IGNORE
	what.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_line.add_child(what)


## A word at the end of the smaller print, in a colour of its own until the card is chosen.
func word(text_of: String, color: Color) -> void:
	var l := Ui.label(text_of, Ui.SMALL, color)
	_colours[l] = color
	beside(l)


## A picture of one height over the title, whatever size it has itself.
func picture(texture: Texture2D) -> TextureRect:
	var r := TextureRect.new()
	r.texture = texture
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	r.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.custom_minimum_size.y = PICTURE
	_words.add_child(r)
	_words.move_child(r, 0)
	_words.add_theme_constant_override("separation", 4)
	return r


## Lets the smaller print take several lines.
func wrap(lines: int) -> void:
	under.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	under.max_lines_visible = lines
