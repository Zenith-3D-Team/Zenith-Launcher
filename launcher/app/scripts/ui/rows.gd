extends Control
## The cards behind the rows of a Godot list (ItemList), as item.gd has them, for lists of thousands: only those in sight are
## drawn, and no row is a node. Made with the list, which it goes behind.

const Ui := preload("res://scripts/ui/ui.gd")

const GAP := 4.0  # between two cards
const BESIDE := 4.0  # and between a card and the scroll bar; rows, and with them long names, end some px before that

var off := {}  # rows that are switched off
var _of: ItemList
var _over := false  # the mouse is on the list
var _ground := Ui.box("deep", 0, 0)
var _looks := {"rest": Ui.box("card", 0, 0), "hover": Ui.box("card_hover", 0, 0), "off": Ui.box("card_off", 0, 0), "chosen": Ui.chosen("mark", 0, 0)}


func _init(of: ItemList) -> void:
	_of = of
	of.theme_type_variation = "Rows"
	show_behind_parent = true
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	of.add_child(self, false, Node.INTERNAL_MODE_FRONT)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	of.draw.connect(queue_redraw)
	of.mouse_entered.connect(_on_mouse.bind(true))
	of.mouse_exited.connect(_on_mouse.bind(false))


func _on_mouse(on: bool) -> void:
	_over = on
	queue_redraw()


## The first row that ends below `at`, px from the first row's top.
func _first(at: float) -> int:
	var low := 0
	var high := _of.item_count
	while low < high:
		var mid := (low + high) / 2
		if _of.get_item_rect(mid).end.y <= at:
			low = mid + 1
		else:
			high = mid
	return low


## What _draw() draws: [[the box, where], ...]. A row with a picture can be higher than one without.
func drawn() -> Array:
	var out: Array = [[_ground, Rect2(Vector2.ZERO, size)]]
	if _of.item_count == 0:
		return out
	var bar := _of.get_v_scroll_bar()
	var from := bar.value
	var end := bar.position.x - BESIDE if bar.visible else size.x - _of.get_item_rect(0).position.x
	var hovered := _of.get_item_at_position(_of.get_local_mouse_position(), true) if _over else -1
	for i in range(_first(from), _of.item_count):
		var r := _of.get_item_rect(i)
		if r.position.y - from >= size.y:
			break
		var look := "chosen" if _of.is_selected(i) else "hover" if i == hovered else "off" if off.has(i) else "rest"
		out.append([_looks[look], Rect2(r.position.x, r.position.y - from + GAP * 0.5, end - r.position.x, r.size.y - GAP)])
	return out


func _draw() -> void:
	for d: Array in drawn():
		draw_style_box(d[0], d[1])
