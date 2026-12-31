extends VBoxContainer
## The list of pages at the left: the mark behind the open one slides from page to page.

const Ui := preload("res://scripts/ui/ui.gd")
const Motion := preload("res://scripts/ui/motion.gd")

var _open: Button
var _mark := Rect2()
var _box := Ui.chosen("mark", 0, 0)
var _tween: Tween
var _news := {}  # buttons with something new behind them

const BREATHS := 3.2  # seconds: two slow glows
const AGAIN := 30.0  # seconds from the start of one to the next

var _marked: Button  # "New" stands at it
var _glow := 0.0  # 0 to 1
var _breath: Tween
var _again := Timer.new()  # runs only while the mark may catch the eye
var _chip := StyleBoxFlat.new()
var _halo := Ui.halo()
var minimised := _is_minimised  # (a test's to say: without a window Godot always says so)


func _init() -> void:
	add_theme_constant_override("separation", 3)
	sort_children.connect(_place)
	_again.wait_time = AGAIN
	_again.timeout.connect(pulse)
	add_child(_again, false, Node.INTERNAL_MODE_BACK)
	_chip.bg_color = Ui.ACCENT
	_chip.set_corner_radius_all(9)


## "New" at the page's name, and with `moving` a soft glow round it now and then.
func flag(b: Button, on: bool, moving := false) -> void:
	var now: Button = b if on else null
	b.accessibility_description = "There is a newer Zenith" if on else ""
	if now != _marked:
		_marked = now
		queue_redraw()
	if on and moving:
		if _again.is_stopped() and is_inside_tree():
			_again.start()
			pulse.call_deferred()
	else:
		_again.stop()
		rest()


## One glow, when anything may move and the window can be seen. Drawn again only while it lasts.
func pulse() -> void:
	rest()
	if _again.is_stopped() or not Motion.allowed() or not is_visible_in_tree() or bool(minimised.call()):
		return
	_breath = create_tween()
	_breath.tween_method(func(way: float) -> void:
		if bool(minimised.call()):
			rest()
			return
		_glow = pow(sin(way * PI), 2.0)
		queue_redraw(), 0.0, 2.0, BREATHS)


func _is_minimised() -> bool:
	return DisplayServer.get_name() != "headless" and get_window().mode == Window.MODE_MINIMIZED


## A glow under way ends at once.
func rest() -> void:
	if _breath != null:
		_breath.kill()
	if _glow != 0.0:
		_glow = 0.0
		queue_redraw()


## The buttons do the switching (a ButtonGroup); this one is the open page's now.
func open(b: Button) -> void:
	if b == _open:
		return
	var from := _mark
	_open = b
	if _tween != null:
		_tween.kill()
	if from.size == Vector2.ZERO or not Motion.allowed():
		_place()
		return
	_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_method(func(way: float) -> void: _to(Rect2(from.position.lerp(b.position, way), b.size)), 0.0, 1.0, Motion.NORMAL)


## A dot at the end of the page's name: there is something new on it. `what`: for a screen reader.
func dot(b: Button, on: bool, what := "There is something new") -> void:
	if on == _news.has(b):
		return
	if on:
		_news[b] = true
	else:
		_news.erase(b)
	b.accessibility_description = what if on else ""
	queue_redraw()


func _place() -> void:
	if _open != null and (_tween == null or not _tween.is_running()):
		_to(_open.get_rect())


func _to(r: Rect2) -> void:
	_mark = r
	queue_redraw()


func _draw() -> void:
	if _mark.size != Vector2.ZERO:
		draw_style_box(_box, _mark)
	if _marked != null:
		if _glow > 0.0:
			Ui.light_up(_halo, _glow)
			draw_style_box(_halo, _marked.get_rect())
		_draw_new(_marked)
	for b: Button in _news:
		if b != _open:
			draw_circle(b.position + Vector2(b.size.x - 16.0, b.size.y * 0.5), Ui.DOT * 0.5, Ui.ACCENT, true, -1.0, true)


func _draw_new(b: Button) -> void:
	var font := b.get_theme_font("font")
	var wide := font.get_string_size("New", HORIZONTAL_ALIGNMENT_LEFT, -1, Ui.SMALL).x + 14.0
	var chip := Rect2(b.position + Vector2(b.size.x - wide - 8.0, roundf(b.size.y * 0.5) - 9.0), Vector2(wide, 18.0))
	draw_style_box(_chip, chip)
	var base := chip.position.y + roundf((chip.size.y + font.get_ascent(Ui.SMALL) - font.get_descent(Ui.SMALL)) * 0.5)
	draw_string(font, Vector2(chip.position.x + 7.0, base), "New", HORIZONTAL_ALIGNMENT_LEFT, -1, Ui.SMALL, Ui.DARK)
