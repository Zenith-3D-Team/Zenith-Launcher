extends PanelContainer
## The home page's stage: what is on it stands before big gears that reach into one another, and they turn while Zenith
## starts, and slowly while its button is under the mouse.

const Ui := preload("res://scripts/ui/ui.gd")
const Motion := preload("res://scripts/ui/motion.gd")
const Gear := preload("res://scripts/ui/gear.gd")
const GLOW := preload("res://assets/glow.tres")

const SIDE := 300.0
const APART := 1.795 * Gear.TIP  # of SIDE: the teeth of one nearly reach the other's ring (at 1.77 they touch it)
const TONE := Color(1, 0.98, 0.95, 0.45)
const BEHIND := Color(0.04, 0.035, 0.03, 0.34)  # a gear's shadow, DROP under it
const DROP := Vector2(0, 7)
const WORDS := 180.0  # px from the left that stay free of gears
const WARM := Color(0.84, 0.6, 0.38, 0.2)  # the light the gears stand in
const GAIN := 1.2  # radians a second, each second
## Each gear's place from the one before it, as an angle; the first stands at the right.
const CHAIN := [2.45, 3.75, 2.6]

var _rim := Ui.rim("stage")
var _picture := Gear.picture()
var _angle := 0.2
var _speed := 0.0
var _wanted := 0.0


func _init() -> void:
	theme_type_variation = "Panel_stage"
	clip_contents = true
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	set_process(false)


## Its gears stand, or go on turning, as those of the stage it takes the place of.
func follow(before: Control) -> void:
	_angle = float(before.get("_angle"))
	_speed = float(before.get("_speed"))


func turn(speed: float) -> void:
	_wanted = speed
	set_process(true)


func _process(delta: float) -> void:
	if not is_visible_in_tree() or not Motion.allowed():
		_speed = 0.0
		set_process(false)
		return
	_speed = move_toward(_speed, _wanted, GAIN * minf(delta, 0.1))
	_angle += _speed * minf(delta, 0.1)
	if _speed == 0.0 and _wanted == 0.0:
		set_process(false)
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and is_visible_in_tree() and _wanted != 0.0:
		set_process(true)


func _draw() -> void:
	draw_texture_rect(GLOW, Rect2(size.x - 820.0, -330.0, 1000.0, 760.0), false, WARM)
	for layer: Array in [[DROP, BEHIND], [Vector2.ZERO, TONE]]:  # no shadow falls on the gear beside it
		for g: Array in gears():
			var tone: Color = layer[1]
			Gear.draw(self, _picture, g[0] + layer[0], SIDE, g[1], Color(tone, tone.a * g[2]))
	draw_set_transform(Vector2.ZERO)
	draw_style_box(_rim, Rect2(Vector2.ZERO, size))


## [[where, its angle, how clear], ...]. One that would stand behind the words is faint or left out.
func gears() -> Array:
	var at := Vector2(size.x - 152.0, 60.0)  # clear of the round corner
	var angle := _angle
	var out: Array = []
	for way: Variant in [null] + CHAIN:
		if way != null:
			at += Vector2.from_angle(float(way)) * SIDE * APART
			angle = 2.0 * float(way) + PI + PI / 8.0 - angle  # it turns the other way, its gap where the other's tooth is
		var clear := clampf((at.x - SIDE * 0.5 - WORDS) / SIDE, 0.0, 1.0)
		if clear > 0.0:
			out.append([at, angle, clear])
	return out
