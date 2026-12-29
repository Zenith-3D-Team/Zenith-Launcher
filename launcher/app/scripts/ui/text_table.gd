extends Container
## A table of a document. A column of short words gets what these need, and those with sentences share the rest, so nothing
## is cut off and little is broken. The rows come one after another (add_row), while the document is being built.

const Ui := preload("res://scripts/ui/ui.gd")

const PAD := Vector2(10, 7)  # px round the words of a cell
const MOST_WORD := 220.0  # px: a longer word may be broken
const SHORT := 0.34  # of the table: up to this a column keeps its lines whole

var columns := 1
var head := false  # the first row has the columns' names
var _least: PackedFloat32Array = []  # of each column: its longest word
var _whole: PackedFloat32Array = []  # all its words in one line
var _cells: Array[RichTextLabel] = []
var _tops: PackedFloat32Array = []  # where each row begins; the last one: where the table ends
var _wide := 0.0


## `cells`: the words of every row, as a reader sees them; for a table without them the columns are alike.
func start(count: int, cells: Array, points := Ui.BODY) -> void:
	columns = count
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_least.resize(count)
	_whole.resize(count)
	var font := Ui.bold() if Ui.bold() != null else ThemeDB.fallback_font
	for row: Array in cells:
		for c in mini(count, row.size()):
			var text := str(row[c])
			for line in text.split("\n"):
				_whole[c] = maxf(_whole[c], font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x if line.length() < 90 else line.length() * points * 0.5)
			for word in text.replace("\n", " ").split(" ", false):
				if word.length() * points * 0.7 > _least[c]:  # else it can't be the widest
					_least[c] = maxf(_least[c], minf(MOST_WORD, font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x + 6.0))
	for c in count:
		_least[c] += PAD.x * 2.0
		_whole[c] = maxf(_whole[c] + PAD.x * 2.0 + 8.0, _least[c])


## After start(): words of a column that are in another font, a wider one.
func also(c: int, text: String, font: Font, points: int) -> void:
	for word in text.split(" ", false):
		_least[c] = maxf(_least[c], minf(MOST_WORD, font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x + 6.0) + PAD.x * 2.0)
	_whole[c] = maxf(_whole[c], font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x + PAD.x * 2.0 + 8.0)


func add_row(cells: Array[RichTextLabel]) -> void:
	for l in cells:
		l.fit_content = false  # the row gives it its height
		l.custom_minimum_size = Vector2.ZERO
		_cells.append(l)
		add_child(l)


## The columns' widths in a table `wide` px wide.
func widths(wide: float) -> PackedFloat32Array:
	var least := _least.duplicate()
	for c in columns:  # a short column isn't broken for the sake of a long one, as far as there is room
		if _whole[c] <= wide * SHORT and _sum(least) - least[c] + _whole[c] <= wide * 0.8:
			least[c] = _whole[c]
	var needs := _sum(least)
	var whole := _sum(_whole)
	var out := PackedFloat32Array()
	for c in columns:
		if whole <= wide:
			out.append(_whole[c] + (wide - whole) * _whole[c] / maxf(1.0, whole))
		elif needs < wide:
			out.append(least[c] + (wide - needs) * (_whole[c] - least[c]) / maxf(1.0, whole - needs))
		else:
			out.append(wide * least[c] / maxf(1.0, needs))
	return out


static func _sum(of: PackedFloat32Array) -> float:
	var out := 0.0
	for x in of:
		out += x
	return out


func _notification(what: int) -> void:
	if what == NOTIFICATION_SORT_CHILDREN:
		_place()
	elif what == NOTIFICATION_DRAW:
		_lines()


func _place() -> void:
	if size.x < columns * 24.0:
		return  # not placed itself yet
	var wide := widths(size.x)
	if absf(_wide - size.x) > 0.5 or _tops.is_empty():
		_tops = PackedFloat32Array([0.0])
	_wide = size.x
	var y := _tops[-1]
	for r in range(_tops.size() - 1, _cells.size() / columns):
		var x := 0.0
		var high := 0.0
		for c in columns:
			var l := _cells[r * columns + c]
			var w := maxf(16.0, floorf(wide[c] - PAD.x * 2.0))
			if absf(l.size.x - w) > 0.5:
				l.size = Vector2(w, 0)
			l.position = Vector2(x + PAD.x, y + PAD.y)
			high = maxf(high, l.get_content_height())
			x += wide[c]
		for c in columns:
			_cells[r * columns + c].size.y = high
		y = ceilf(y + high + PAD.y * 2.0)
		_tops.append(y)
	if absf(custom_minimum_size.y - y) > 0.5:
		custom_minimum_size.y = y
	queue_redraw()


func _lines() -> void:
	if _tops.size() < 2:
		return
	var line: Color = Ui.BOXES["card"][2]
	draw_style_box(Ui.box("deep", 0, 0), Rect2(0, 0, size.x, _tops[-1]))
	if head:
		draw_style_box(Ui.box("card", 0, 0), Rect2(0, 0, size.x, _tops[1]))
	for r in range(2 if head else 1, _tops.size() - 1):
		draw_rect(Rect2(1, _tops[r], size.x - 2.0, 1), line)
