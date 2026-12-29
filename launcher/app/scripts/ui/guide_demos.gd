extends RefCounted
## The few figures of the Guide that one can try. A page names one (<figure data-demo="belt_blocks"> in docs/systems) and
## has a still picture of it as well, for whoever reads the page elsewhere. They move only while they are in sight, and
## never by themselves with "Reduce motion" on.

const Ui := preload("res://scripts/ui/ui.gd")
const Motion := preload("res://scripts/ui/motion.gd")

const NAMES := ["belt_blocks"]


static func make(name: String) -> Control:
	match name:
		"belt_blocks":
			return BeltBlocks.new()
	return null


## A belt whose items are handled in blocks; its end can be blocked.
class BeltBlocks extends VBoxContainer:
	const LONG := 100.0  # of the belt; an item and the next are GAP apart
	const GAP := 4.0
	const SPEED := 8.0  # a second
	const ITEMS := 15

	var _at: PackedFloat32Array = []  # of each item, the foremost first
	var _still: Array[bool] = []
	var _blocked := false
	var _playing := false
	var _belt := Control.new()
	var _says := Ui.label("", Ui.BODY, Ui.TEXT, true)
	var _play: Button
	var _block: Button

	func _init() -> void:
		add_theme_constant_override("separation", 10)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_belt.custom_minimum_size.y = 104
		_belt.draw.connect(_paint)
		_play = Ui.button("Pause", _toggle)
		_block = Ui.button("Block the end", _stop_end)
		add_child(_belt)
		add_child(_says)
		add_child(Ui.row([_play, _block, Ui.button("Start again", _again)]))
		_again()

	func _ready() -> void:
		_playing = Motion.allowed()
		_play.text = "Pause" if _playing else "Play"

	func _again() -> void:
		_at.clear()
		_still.clear()
		for n in ITEMS:
			_at.append(74.0 - n * GAP - (14.0 if n > 6 else 0.0))
			_still.append(false)
		_blocked = false
		_block.text = "Block the end"
		_show()

	func _toggle() -> void:
		_playing = not _playing
		_play.text = "Pause" if _playing else "Play"

	func _stop_end() -> void:
		_blocked = not _blocked
		_block.text = "Unblock the end" if _blocked else "Block the end"
		if not _playing:  # what it comes to, at once
			for n in 40:
				step(0.1)
		_show()

	func _process(delta: float) -> void:
		if not _playing or Motion.asleep or not is_visible_in_tree() or not get_viewport_rect().intersects(_belt.get_global_rect()):
			return
		step(minf(delta, 0.1))
		_show()

	func step(seconds: float) -> void:
		var limit := LONG - 3.0 if _blocked else 1.0e9
		for n in _at.size():
			var to := minf(_at[n] + SPEED * seconds, limit)
			_still[n] = to <= _at[n] + 0.0001
			_at[n] = maxf(_at[n], to)
			limit = _at[n] - GAP
		while not _blocked and _at[0] > LONG + 2.0:  # off the end: it comes in again behind the last one
			_at.remove_at(0)
			_still.remove_at(0)
			_at.append(minf(-2.0, _at[-1] - GAP))
			_still.append(false)

	## [first item, last item, whether it stands] of each group that moves together.
	func blocks() -> Array:
		var out: Array = []
		for n in _at.size():
			if _at[n] < 0.0 or _at[n] > LONG:
				continue
			if not out.is_empty() and _still[n] == out[-1][2] and _at[out[-1][1]] - _at[n] <= GAP + 0.3:
				out[-1][1] = n
			else:
				out.append([n, n, _still[n]])
		return out

	func _show() -> void:
		var there := 0
		for x in _at:
			there += int(x >= 0.0 and x <= LONG)
		_says.text = "Item by item, Zenith would work out %d places. In blocks it is %d." % [there, blocks().size()]
		_belt.queue_redraw()

	func _paint() -> void:
		var wide := _belt.size.x
		var y := 40.0
		var place := func(x: float) -> float: return 14.0 + x / LONG * (wide - 28.0)
		var r := minf(8.0, (wide - 28.0) * GAP / LONG * 0.5 - 1.5)
		var font := _belt.get_theme_font("font", "Label")
		_belt.draw_rect(Rect2(4, y - 12.0, wide - 8.0, 24), Ui.FIGURE["line"])
		for x in _at:
			if x >= 0.0 and x <= LONG:
				_belt.draw_circle(Vector2(place.call(x), y), r, Ui.FIGURE["accent2"], true, -1.0, true)
		for b: Array in blocks():
			var from: float = place.call(_at[b[1]]) - r - 4.0
			var to: float = place.call(_at[b[0]]) + r + 4.0
			_belt.draw_rect(Rect2(from, y - 20.0, to - from, 40), Ui.FIGURE["accent"], false, 2.0)
			var word := "standing" if b[2] else "moving"
			var half := font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, Ui.SMALL).x * 0.5
			if to - from > half * 2.0:
				_belt.draw_string(font, Vector2((from + to) * 0.5 - half, y + 40.0), word, HORIZONTAL_ALIGNMENT_LEFT, -1, Ui.SMALL, Ui.FIGURE["fg"])
		if _blocked:
			_belt.draw_rect(Rect2(wide - 9.0, y - 20.0, 5, 40), Ui.FIGURE["fg"])
