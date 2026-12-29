extends HBoxContainer
## The turning gear and what is being done, for whatever takes a moment. It shows after a third of a second, so that what
## is quick doesn't flash; its place is kept meanwhile.

const Ui := preload("res://scripts/ui/ui.gd")
const Gear := preload("res://scripts/ui/gear.gd")

const AFTER := 0.33

var words: Label
var _gear: Gear
var _timer := Timer.new()


func _init(text := "", side := 28.0) -> void:
	add_theme_constant_override("separation", 10)
	alignment = BoxContainer.ALIGNMENT_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gear = Gear.new(side)
	words = Ui.label(text, Ui.BODY, Ui.MUTED)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_gear)
	add_child(words)
	_timer.one_shot = true
	_timer.wait_time = AFTER
	_timer.timeout.connect(func() -> void: modulate.a = 1.0)
	add_child(_timer)
	visible = false


func start(text := "") -> void:
	if text != "":
		words.text = text
	if visible:
		return
	modulate.a = 0.0
	visible = true
	_gear.turn()
	if _timer.is_inside_tree():
		_timer.start()
	else:
		_timer.autostart = true


func stop() -> void:
	visible = false
	_timer.stop()
	_gear.turn(0.0)
