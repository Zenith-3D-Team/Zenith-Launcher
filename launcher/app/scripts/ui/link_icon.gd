extends Button
## One of the icons at the bottom left. When the mouse or the focus comes, a tile lights up behind it, and it hops and
## grows. The marks aren't ours: they are only made larger or smaller, never tilted, bent or coloured.

const Motion := preload("res://scripts/ui/motion.gd")

const SIDE := 36.0
const GROWN := 1.14
const HOP := 5.0  # px

var _picture := TextureRect.new()
var _tween: Tween


func start(title: String, address: String, picture: Texture2D) -> void:
	name = title
	accessibility_name = title
	tooltip_text = "%s\n%s" % [title, address]
	theme_type_variation = "IconLink"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	custom_minimum_size.y = SIDE + 6.0
	pressed.connect(func() -> void: OS.shell_open(address))
	_picture.texture = picture
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_picture.pivot_offset = Vector2(SIDE, SIDE) * 0.5
	add_child(_picture)
	_picture.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_picture.offset_left = -SIDE * 0.5
	_picture.offset_top = -SIDE * 0.5
	_picture.offset_right = SIDE * 0.5
	_picture.offset_bottom = SIDE * 0.5
	mouse_entered.connect(_lively.bind(true))
	mouse_exited.connect(_lively.bind(false))
	focus_entered.connect(_lively.bind(true))
	focus_exited.connect(_lively.bind(false))
	button_down.connect(func() -> void: _go(0.92, 0.08))
	button_up.connect(func() -> void: _lively(is_hovered()))


func _go(to: float, seconds: float) -> Tween:
	if _tween != null:
		_tween.kill()
	if not Motion.allowed():
		_picture.scale = Vector2.ONE
		_picture.position.y = _rest()
		return null
	_tween = create_tween()
	_tween.tween_property(_picture, "scale", Vector2(to, to), seconds).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	return _tween


func _rest() -> float:
	return (size.y - SIDE) * 0.5


func _lively(on: bool) -> void:
	var t := _go(GROWN if on else 1.0, 0.22)
	if t == null:
		return
	if not on:
		t.parallel().tween_property(_picture, "position:y", _rest(), 0.12)
		return
	t.parallel().tween_property(_picture, "position:y", _rest() - HOP, 0.09).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	t.tween_property(_picture, "position:y", _rest(), 0.13).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
