extends Control
## Zenith's gear, out of its logo (assets/branding): it turns while something is going on. It gathers speed and runs out
## again; standing still it costs nothing. With "Reduce motion" it stands, so there are always words beside it.

const Motion := preload("res://scripts/ui/motion.gd")
const PICTURE := "res://assets/branding/gear.png"  # David's (Vasillo): a fork that hasn't asked has none
const TIP := 0.492  # of its side: from its middle to a tooth's end
const PLAIN := Color(0.72, 0.42, 0.19)  # the ring in its place

const WORKING := 2.2  # radians a second
const GAIN := 7.0  # radians a second, each second

var tone := Color.WHITE
var _picture := picture()
var _angle := 0.0
var _speed := 0.0
var _wanted := 0.0


func _init(side := 24.0) -> void:
	custom_minimum_size = Vector2(side, side)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	set_process(false)


## Null without it: draw() draws a ring then.
static func picture() -> Texture2D:
	return load(PICTURE) if ResourceLoader.exists(PICTURE) else null


## Leaves `on` with the gear's transform.
static func draw(on: CanvasItem, gear: Texture2D, at: Vector2, side: float, angle: float, by: Color) -> void:
	on.draw_set_transform(at, angle)
	if gear != null:
		on.draw_texture_rect(gear, Rect2(Vector2(side, side) * -0.5, Vector2(side, side)), false, by)
	else:
		on.draw_arc(Vector2.ZERO, side * 0.32, 0.0, TAU, 96, PLAIN * by, side * 0.17, true)


## `speed`: radians a second, 0 to run out.
func turn(speed := WORKING) -> void:
	_wanted = speed
	set_process(true)


func turning() -> bool:
	return _wanted != 0.0


func _process(delta: float) -> void:
	if not is_visible_in_tree() or not Motion.allowed():
		_speed = 0.0
		set_process(false)
		return
	_speed = move_toward(_speed, _wanted, GAIN * minf(delta, 0.1))
	_angle = fmod(_angle + _speed * minf(delta, 0.1), TAU)
	if _speed == 0.0 and _wanted == 0.0:
		set_process(false)
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and is_visible_in_tree() and _wanted != 0.0:
		set_process(true)


func _draw() -> void:
	draw(self, _picture, size * 0.5, minf(size.x, size.y), _angle, tone)
