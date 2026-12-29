extends Texture2D
## A key of the keyboard, or a short mark, in the middle of a text: add_image() of a RichTextLabel takes it for a picture
## and lets it draw itself, so it has its box and is as sharp as the words beside it at every scale.

const Ui := preload("res://scripts/ui/ui.gd")

const SIDE := 7.0  # px beside the words

var words := ""
var _box: StyleBox
var _font: Font
var _points := Ui.BODY
var _color := Ui.TEXT
var _size := Vector2i.ONE


## `line`: how high a line of the text around it is; the key is never higher, so the lines keep their distance.
static func key(name: String, points: int) -> Texture2D:
	return _make(name, Ui.box("key", 0, 0), points - 1, Ui.TEXT, points)


static func mark(text: String, points: int) -> Texture2D:
	return _make(text, Ui.box("note", 0, 0), points - 2, Ui.ACCENT, points)


static func _make(text: String, box: StyleBox, points: int, color: Color, line: int) -> Texture2D:
	var k := new()
	k.words = text
	k._box = box
	k._font = Ui.bold() if Ui.bold() != null else ThemeDB.fallback_font
	k._points = points
	k._color = color
	var wide := k._font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x
	var high := k._font.get_height(line)
	k._size = Vector2i(ceili(maxf(wide + SIDE * 2.0, high)), ceili(high))
	return k


func _get_width() -> int:
	return _size.x


func _get_height() -> int:
	return _size.y


func _has_alpha() -> bool:
	return true


func _draw(item: RID, at: Vector2, tint: Color, transpose: bool) -> void:
	_draw_rect(item, Rect2(at, _size), false, tint, transpose)


func _draw_rect(item: RID, rect: Rect2, _tile: bool, _tint: Color, _transpose: bool) -> void:
	rect = rect.grow_individual(-1.0, -1.0, -1.0, -1.0)
	_box.draw(item, rect)
	var wide := _font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, _points).x
	var up := _font.get_ascent(_points)
	var base := rect.position.y + (rect.size.y - _font.get_height(_points)) * 0.5 + up
	_font.draw_string(item, Vector2(roundf(rect.position.x + (rect.size.x - wide) * 0.5), base), words, HORIZONTAL_ALIGNMENT_LEFT, -1, _points, _color)
