extends Control
## Science packs side by side, in as many lines as they need: those that weren't used yet are faint.

const Ui := preload("res://scripts/ui/ui.gd")

const GAP := 3.0

var _packs: Array  # core/progress.gd packs()'s
var _side: float
var _lines: bool


## `lines`: more than one of them when there isn't room, else it is as wide as all of them.
func _init(packs: Array, side: float, lines := false) -> void:
	_packs = packs
	_side = side
	_lines = lines
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	mouse_filter = Control.MOUSE_FILTER_PASS if lines else Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(0.0 if lines else packs.size() * (side + GAP) - GAP, side)
	resized.connect(_fit)


func _in_line() -> int:
	return maxi(1, int((size.x + GAP) / (_side + GAP))) if _lines else maxi(1, _packs.size())


func _fit() -> void:
	custom_minimum_size.y = ceilf(float(_packs.size()) / _in_line()) * (_side + GAP) - GAP
	queue_redraw()


func _place(i: int) -> Rect2:
	return Rect2(Vector2(i % _in_line(), i / _in_line()) * (_side + GAP), Vector2(_side, _side))


func _draw() -> void:
	for i in _packs.size():
		draw_texture_rect(_packs[i]["icon"], _place(i), false, Ui.WHOLE if _packs[i]["done"] else Ui.NOT_YET)


func _get_tooltip(at: Vector2) -> String:
	for i in _packs.size():
		if _place(i).has_point(at):
			return str(_packs[i]["name"]) + ("" if _packs[i]["done"] else ", not used yet")
	return ""
