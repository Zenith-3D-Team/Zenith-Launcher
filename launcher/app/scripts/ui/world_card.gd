extends "res://scripts/ui/item.gd"
## A world in the list of worlds: a small picture, its name and what there is of it, and a mark that opens it when it has
## several saves. Or, as a row, one of those saves.

const THUMB := Vector2(62, 46)
const BESIDE := 12.0  # px between the picture and the words
const MARK := 34.0  # px wide
const PACK := 20.0  # px a science pack
const PackRow := preload("res://scripts/ui/pack_row.gd")
const WORDS := 240.0  # px that the words keep beside the packs

var _thumb: PanelContainer = null
var _picture: TextureRect
var _instead: TextureRect
var _mark: Button = null
var _open := false
var _packs: Control = null


## A save of a world that is open: all on one line.
static func row(name_of: String, about: String, action: Callable, tip := "") -> Button:
	var c: Button = (load("res://scripts/ui/world_card.gd") as GDScript).new(name_of, about, action, tip)
	c.call("_flatten")
	return c


func _init(name_of := "", about := "", action := Callable(), tip := "") -> void:
	super(name_of, about, action, tip)
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	toggle_mode = true


func _flatten() -> void:
	_words.remove_child(title)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_line.add_child(title)
	_line.move_child(title, 0)
	_line.add_theme_constant_override("separation", 12)
	under.size_flags_horizontal = Control.SIZE_SHRINK_END
	under.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING


## Room for its picture; until there is one, and without one, the mark of a world.
func with_picture(texture: Texture2D) -> void:
	_picture = TextureRect.new()
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_instead = Ui.icon("worlds", 22, Ui.MUTED)
	_instead.modulate.a = 0.6
	_instead.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_thumb = Ui.panel("thumb", _picture)
	_thumb.add_child(_instead)
	for c: Control in [_thumb, _picture, _instead]:
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_thumb.custom_minimum_size = THUMB
	add_child(_thumb)
	show_picture(texture)
	_fit()


func show_picture(texture: Texture2D) -> void:
	_picture.texture = texture
	_instead.visible = texture == null


## The mark at the right, for a world with several saves; `turn` is called when it is pressed. The keyboard has Left, Right
## and Enter on the card itself.
func can_open(open: bool, turn: Callable, tip: String) -> void:
	_open = open
	_mark = Button.new()
	_mark.theme_type_variation = "IconLink"
	_mark.focus_mode = Control.FOCUS_NONE
	_mark.tooltip_text = tip
	_mark.accessibility_name = tip
	_mark.pressed.connect(turn)
	_mark.draw.connect(func() -> void: _mark.draw_polyline(shape(_mark.size * 0.5, _open), Ui.ON_MARK if button_pressed else Ui.CAPTION, 2.0, true))
	add_child(_mark)
	_fit()


## The science packs its world has got to (core/progress.gd packs()), at the right where there is room.
func with_packs(packs: Array) -> void:
	_packs = PackRow.new(packs, PACK)
	add_child(_packs)
	resized.connect(_fit)
	_fit()


static func shape(at: Vector2, open: bool) -> PackedVector2Array:
	return PackedVector2Array([at + Vector2(-5, -2.5), at + Vector2(0, 2.5), at + Vector2(5, -2.5)] if open
		else [at + Vector2(-2.5, -5), at + Vector2(2.5, 0), at + Vector2(-2.5, 5)])


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAW and _mark != null:
		_mark.queue_redraw()  # its colour is the card's


func _fit() -> void:
	super()
	if not is_inside_tree():
		return
	var room := get_theme_stylebox("normal")
	if _thumb != null:
		_words.offset_left += THUMB.x + BESIDE - 6.0  # nearer to the edge than words are
		custom_minimum_size.y = maxf(custom_minimum_size.y, THUMB.y + room.get_minimum_size().y)
		_thumb.position = Vector2(room.get_margin(SIDE_LEFT) - 6.0, (custom_minimum_size.y - THUMB.y) * 0.5)
		_thumb.size = THUMB
		(_words as VBoxContainer).alignment = BoxContainer.ALIGNMENT_CENTER
	if _mark != null:
		_words.offset_right -= MARK - 4.0
		_mark.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
		_mark.offset_left = -MARK - 4.0
		_mark.offset_right = -4.0
		_mark.offset_top = 4.0
		_mark.offset_bottom = -4.0
	if _packs != null:
		var wide := _packs.custom_minimum_size
		var left := size.x + _words.offset_right - wide.x
		_packs.visible = left - _words.offset_left >= WORDS
		if _packs.visible:
			_packs.position = Vector2(left, (size.y - wide.y) * 0.5)
			_packs.size = wide
			_words.offset_right -= wide.x + BESIDE
