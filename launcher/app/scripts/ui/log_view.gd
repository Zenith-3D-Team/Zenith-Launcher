extends Control
## A log on the page: only the lines in sight are drawn, so its length doesn't matter. Whole lines are chosen, with the mouse or
## the keyboard. core/log_text.gd says what the rows are.

const Ui := preload("res://scripts/ui/ui.gd")
const LogText := preload("res://scripts/core/log_text.gd")

signal moved  # by the player: at_end() says whether it is at the end
signal picked  # other lines are chosen
signal fold_pressed(fold: int)  # its first line

const POINTS := Ui.SMALL
const EDGE := 8  # px
const WHEEL := 3  # rows
const NOTE := 36  # characters
const STILL := 4.0  # px the mouse may move in a click before it is a drag
const SHORT_OF := 3  # rows left over the line that go_to() shows

var words := ""  # what was searched for
var _log: LogText = null
var _at: PackedInt32Array = []
var _times: PackedInt32Array = []
var _of: PackedInt32Array = []
var _last: PackedInt32Array = []
var _top := 0  # the first row in sight
var _left := 0  # characters out of sight on the left
var _from := -1  # chosen: from this line to _to, which is the one the keys move
var _to := -1
var _dragging := false
var _pressed := 0.0  # where, and where the mouse is since
var _mouse_y := 0.0
var _down := VScrollBar.new()
var _across := HScrollBar.new()
var _font: Font = Ui.mono()
var _wide := 7.0  # px of a character
var _high := 18.0  # px of a row
var _folds := 0  # characters of the highest count
var _notes := 0  # and room for what stands behind its line


func _init() -> void:
	focus_mode = Control.FOCUS_ALL
	clip_contents = true
	accessibility_name = "The log"
	# Many of them: the width of a text is rounded up to whole px.
	_wide = maxf(1.0, _font.get_string_size("0".repeat(500), HORIZONTAL_ALIGNMENT_LEFT, -1, POINTS).x / 500.0)
	_high = ceilf(_font.get_height(POINTS)) + 3.0
	_down.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	_across.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	add_child(_down, false, Node.INTERNAL_MODE_BACK)
	add_child(_across, false, Node.INTERNAL_MODE_BACK)
	_down.scrolling.connect(func() -> void: _scroll_to(roundi(_down.value)))
	_across.scrolling.connect(func() -> void:
		_left = roundi(_across.value)
		queue_redraw())
	resized.connect(_fit)
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)
	set_process(false)


## Nothing is chosen any more.
func forget() -> void:
	_from = -1
	_to = -1
	queue_redraw()


## `shown` is from LogText.rows(). The first line in sight stays there, unless `end`; with `around` the chosen one does.
func put(log: LogText, shown: Array, end := false, around := false) -> void:
	var stays := _at[_top] if _top < _at.size() else 0
	var under := 0  # rows from the top
	if around and _to >= 0 and shows(_to) and _at.bsearch(_to) >= _top and _at.bsearch(_to) < _top + _fits():
		under = _at.bsearch(_to) - _top
		stays = _to
	elif LogText.fold_of(stays, shown) >= 0:
		stays = LogText.fold_of(stays, shown)  # closed from its middle
	# Of a very long log the middle is left out, so other lines may have these numbers when it has grown.
	if log != _log and _to >= 0 and (_log == null or maxi(_from, _to) >= log.lines.size() or log.lines[_to] != _log.lines[_to] or log.lines[_from] != _log.lines[_from]):
		forget()
	_log = log
	_at = shown[0]
	_times = shown[1]
	_of = shown[2]
	_last = shown[3]
	_folds = 0
	for n in _times:
		_folds = maxi(_folds, absi(n) if n != 1 else 0)
	_notes = NOTE if _folds > 0 and _log.timed else 0
	_folds = str(_folds).length() + 1 if _folds > 0 else 0
	_top = _at.size() if end else _at.bsearch(stays) - under
	_fit()


func at_end() -> bool:
	return _top >= _last_top()


func to_end() -> void:
	_top = _last_top()
	_fit()


## The line the keys are on, -1 while none is chosen.
func here() -> int:
	return _to if _to >= 0 else -1


func shows(line: int) -> bool:
	var r := _at.bsearch(line)
	return r < _at.size() and _at[r] == line


## Chooses a line, or an error with its stack, and brings it into sight.
func go_to(line: int) -> void:
	_choose_all_of(line)
	var r := _at.bsearch(line)
	if r < _top or r >= _top + _fits():
		_top = r - SHORT_OF
	_fit()
	picked.emit()
	moved.emit()


func _choose_all_of(line: int) -> void:
	_to = line
	_from = line
	if _log.level[line] != LogText.PLAIN and _log.entry(line).x == line:
		_from = _log.entry(line).y
	queue_redraw()


func choose_all() -> void:
	if not _at.is_empty():
		_from = _at[0]
		_to = _at[-1]
		queue_redraw()
		picked.emit()


## The rows that are chosen: [the first, one past the last].
func chosen() -> Vector2i:
	if _to < 0 or _at.is_empty():
		return Vector2i.ZERO
	return Vector2i(_at.bsearch(mini(_from, _to)), _at.bsearch(maxi(_from, _to), false))


## Behind the first line of what repeats: when it came, if its lines have times.
func _note(row: int) -> String:
	return _log.between(_at[row], _last[row]) if _times[row] > 1 else ""


## The row with the number of the closed fold that `row` is in, -1 when it is in none.
func _counted(row: int) -> int:
	while _of[row] >= 0 and _times[row] == 1 and row > 0 and _of[row - 1] == _of[row]:
		row -= 1
	return row if _times[row] > 1 else -1


## The chosen lines as they are shown, `most` at most and `letters` of each: [text, the first line, the last line].
func chosen_text(most := 0, letters := 0) -> Array:
	var c := chosen()
	if c.x >= c.y:
		return ["", -1, -1]
	var out := PackedStringArray()
	var until := c.y if most <= 0 else mini(c.y, c.x + most)
	for r in range(c.x, until):
		var line := _log.lines[_at[r]]
		if letters > 0 and line.length() > letters:
			line = line.left(letters) + "…"
		var by := r if _times[r] > 1 else _counted(r) if r == c.x else -1
		if by >= 0:
			var under := r + 1
			while under < until and _times[under] == 1 and _of[under] == _of[r]:
				under += 1
			var with := "" if under == r + 1 else ", with the line under it" if under == r + 2 else ", with the %d lines under it" % (under - r - 1)
			line += "   (%d times in the log%s%s)" % [_times[by], with, ", " + _note(by) if _note(by) != "" else ""]
		out.append(line)
	return ["\n".join(out), _at[c.x], _at[until - 1]]


# --- what is in sight ----------------------------------------------------------------------------------------------

func _fits() -> int:
	return maxi(1, int((size.y - EDGE - (_across.size.y if _across.visible else 0.0)) / _high))


func _last_top() -> int:
	return maxi(0, _at.size() - _fits())


func _number_wide() -> float:
	return str(_log.lines.size() if _log != null else 0).length() * _wide


## Where the lines begin.
func _text_x() -> float:
	return EDGE + _number_wide() + 12.0 + (_folds * _wide + 24.0 if _folds > 0 else 0.0)


func _columns() -> int:
	return maxi(1, int((size.x - _text_x() - _down.size.x) / _wide))


func _fit() -> void:
	var widest := _log.widest + _notes if _log != null else 0
	_across.visible = widest > _columns()
	_across.max_value = widest + 2
	_across.page = _columns()
	_left = clampi(_left, 0, maxi(0, widest + 2 - _columns())) if _across.visible else 0
	_across.set_value_no_signal(_left)
	_across.offset_right = -_down.size.x
	_top = clampi(_top, 0, _last_top())
	_down.visible = _at.size() > _fits()
	_down.max_value = _at.size()
	_down.page = _fits()
	_down.set_value_no_signal(_top)
	queue_redraw()


func _scroll_to(row: int) -> bool:
	var was := _top
	_top = clampi(row, 0, _last_top())
	_fit()
	if _top != was:
		moved.emit()
	return _top != was


func _scroll_across(by: int) -> bool:
	var was := _left
	_left += by
	_fit()
	return _left != was


## What _draw() puts on the ground, in order: ["box", Rect2, Color], ["ring", Rect2, Color], ["text", where its line stands, text,
## Color] and ["fold", its middle, whether it is open].
func drawn() -> Array:
	var out: Array = []
	if _log == null:
		return out
	var x := _text_x()
	var number := _number_wide()
	var c := chosen()
	var columns := _columns() + 1
	for r in range(_top, mini(_top + _fits() + 1, _at.size())):
		var line := _at[r]
		var y := EDGE * 0.5 + (r - _top) * _high
		var base := y + 1.5 + _font.get_ascent(POINTS)
		var on := r >= c.x and r < c.y
		if on:
			out.append(["box", Rect2(0, y, size.x, _high), Ui.BOXES["mark"][0]])
		var kind := _log.level[line]
		var color := Ui.TEXT
		if kind != LogText.PLAIN:
			color = Ui.BAD if kind == LogText.ERROR else Ui.WARN
			out.append(["box", Rect2(x - 7.0, y, 3.0, _high), color])
			if _log.entry(line).x != line:
				color = Ui.MUTED
		var row := _log.lines[line].replace("\t", "    ").strip_escapes()
		if words != "":
			var hit := row.findn(words)
			while hit >= 0 and hit < _left + columns:
				var box := Rect2(x + (hit - _left) * _wide, y + 1.0, words.length() * _wide, _high - 2.0).intersection(Rect2(x, y, size.x, _high))
				if box.size.x > 0.0:
					out.append(["box", box, Ui.FOUND])
					if on:
						out.append(["ring", box, Ui.ACCENT])
				hit = row.findn(words, hit + words.length())
		out.append(["text", Vector2(EDGE + number - str(line + 1).length() * _wide, base), str(line + 1), Ui.ON_MARK if on else Ui.FAINT])
		if _times[r] != 1:
			var many := "×%d" % absi(_times[r])
			out.append(["fold", Vector2(EDGE + number + 18.0, y + _high * 0.5), _times[r] < 0])
			out.append(["text", Vector2(EDGE + number + 26.0, base), many, Ui.ON_MARK if on else Ui.ACCENT])
		elif _of[r] >= 0:
			out.append(["box", Rect2(EDGE + number + 17.0, y, 1.0, _high), Ui.ACCENT])
		var note := _note(r)
		if note != "" and row.length() + 3 >= _left:
			out.append(["text", Vector2(x + (row.length() + 3 - _left) * _wide, base), note, Ui.ON_MARK if on else Ui.FAINT])
		out.append(["text", Vector2(x, base), row.substr(_left, columns), Ui.ON_MARK if on else color])
	return out


func _draw() -> void:
	var all := Rect2(Vector2.ZERO, size)
	draw_style_box(get_theme_stylebox("panel", "ItemList"), all)
	for d: Array in drawn():
		match str(d[0]):
			"box":
				draw_rect(d[1], d[2])
			"ring":
				draw_rect((d[1] as Rect2).grow(-0.5), d[2], false, 1.0)
			"text":
				draw_string(_font, d[1], d[2], HORIZONTAL_ALIGNMENT_LEFT, -1, POINTS, d[3])
			"fold":
				draw_colored_polygon(fold_mark(d[1], d[2]), Ui.ACCENT)
	if has_focus(true):
		draw_style_box(get_theme_stylebox("focus", "ItemList"), all)


static func fold_mark(at: Vector2, open: bool) -> PackedVector2Array:
	return PackedVector2Array([at + Vector2(-4, -2), at + Vector2(4, -2), at + Vector2(0, 3)] if open else [at + Vector2(-2, -4), at + Vector2(3, 0), at + Vector2(-2, 4)])


# --- the mouse and the keys ----------------------------------------------------------------------------------------

func _row_at(y: float) -> int:
	return clampi(_top + floori((y - EDGE * 0.5) / _high), 0, _at.size() - 1)


func _pick(row: int, more: bool) -> void:
	_to = _at[clampi(row, 0, _at.size() - 1)]
	if not more or _from < 0:
		_from = _to
	queue_redraw()
	picked.emit()


func _gui_input(event: InputEvent) -> void:
	if _at.is_empty():
		return
	var button := event as InputEventMouseButton
	var motion := event as InputEventMouseMotion
	if button != null:
		_mouse(button)
	elif motion != null:
		_drag(motion)
	elif event is InputEventKey and event.is_pressed():
		if _key(event as InputEventKey):
			accept_event()


func _mouse(b: InputEventMouseButton) -> void:
	if b.button_index == MOUSE_BUTTON_LEFT:
		_dragging = false
		set_process(false)
		if b.pressed and b.position.y < EDGE * 0.5 + (_at.size() - _top) * _high:
			var row := _row_at(b.position.y)
			if _times[row] != 1 and b.double_click or _of[row] >= 0 and b.position.x < _text_x() - 8.0 and b.position.x > EDGE + _number_wide():
				fold_pressed.emit(_of[row])
			else:
				_pick(row, b.shift_pressed)
				if b.double_click and _log.level[_at[row]] != LogText.PLAIN:
					_choose_all_of(_log.entry(_at[row]).x)
					picked.emit()
				else:
					_dragging = true
					_pressed = b.position.y
		accept_event()
	elif b.pressed:
		var way: int = {MOUSE_BUTTON_WHEEL_UP: -1, MOUSE_BUTTON_WHEEL_DOWN: 1, MOUSE_BUTTON_WHEEL_LEFT: -1, MOUSE_BUTTON_WHEEL_RIGHT: 1}.get(b.button_index, 0)
		if way == 0:
			return
		var across := b.shift_pressed or b.button_index in [MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]
		if _scroll_across(way * 12) if across else _scroll_to(_top + way * maxi(1, roundi(WHEEL * b.factor))):
			accept_event()


## While the button is down: the lines up to the mouse. Only the mouse's own word counts: asked where it is after a click, it can
## be somewhere else already, or the lines have moved under it.
func _drag(m: InputEventMouseMotion) -> void:
	if not _dragging:
		return
	if m.button_mask & MOUSE_BUTTON_MASK_LEFT == 0:  # let go where nobody heard it
		_dragging = false
		set_process(false)
		return
	if not is_processing() and absf(m.position.y - _pressed) < STILL:
		return
	_mouse_y = m.position.y
	_choose_to_mouse()
	set_process(true)


## And on past the edge, also when it is held still there.
func _process(_delta: float) -> void:
	if not _at.is_empty() and (_mouse_y < 0.0 or _mouse_y > size.y) and _scroll_to(_top + (-1 if _mouse_y < 0.0 else 1)):
		_choose_to_mouse()


func _choose_to_mouse() -> void:
	var row := _row_at(clampf(_mouse_y, 0.0, _fits() * _high))
	if _at[row] != _to:
		_pick(row, true)


func _key(e: InputEventKey) -> bool:
	var row := _at.bsearch(_to) if _to >= 0 else _top - 1
	var to := row
	if e.is_action("ui_up"):
		to = row - 1 if _to >= 0 else _top
	elif e.is_action("ui_down"):
		to = row + 1
	elif e.is_action("ui_page_up"):
		to = maxi(0, row - _fits())
	elif e.is_action("ui_page_down"):
		to = row + _fits()
	elif e.is_action("ui_home"):
		to = 0
		_left = 0
	elif e.is_action("ui_end"):
		to = _at.size() - 1
	elif e.is_action("ui_left") or e.is_action("ui_right"):
		_scroll_across(12 if e.is_action("ui_right") else -12)
		return true
	elif e.is_action("ui_accept"):
		if _to >= 0 and row < _times.size() and _times[row] != 1 and not e.echo:
			fold_pressed.emit(_of[row])
		return true
	elif e.is_action("ui_text_select_all"):
		choose_all()
		return true
	else:
		return false
	to = clampi(to, 0, _at.size() - 1)
	_pick(to, e.shift_pressed)
	if to < _top or to >= _top + _fits():
		_scroll_to(to if to < _top else to - _fits() + 1)
	return true
