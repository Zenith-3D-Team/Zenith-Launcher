extends RefCounted
## What moves in the launcher: short, and only in how it is drawn (Control's offset transform, visual only), so a control
## is where it was for every click meanwhile. Nothing moves with "Reduce motion" on, without a window, or while the window
## is hidden or Zenith runs: what is asked for then is there at once.

const QUICK := 0.15  # seconds
const NORMAL := 0.2
const SLOW := 0.25

## The launcher's setting: "auto" (as the system says), "on" or "off" (Reduce motion).
static var reduce := "auto"
static var asleep := false  # Zenith runs
static var windowless := DisplayServer.get_name() == "headless"


static func allowed() -> bool:
	if asleep or windowless:
		return false
	return reduce == "off" or reduce != "on" and DisplayServer.accessibility_should_reduce_animation() != 1


## Fades in, and slides to its place from `from` px beside it.
static func appear(c: Control, from := Vector2(0, 10), seconds := NORMAL) -> void:
	var t := _start(c)
	if t == null:
		return
	c.modulate.a = 0.0
	c.offset_transform_position = from
	t.set_parallel()
	t.tween_property(c, "modulate:a", 1.0, seconds)
	t.tween_property(c, "offset_transform_position", Vector2.ZERO, seconds)


## Fades out where it is, and calls `then`: at once when nothing may move.
static func leave(c: Control, then: Callable) -> void:
	var t := _start(c)
	if t == null:
		then.call()
		return
	t.tween_property(c, "modulate:a", 0.0, QUICK)
	t.tween_callback(then)


## A dialog's box: grows the last bit to its size.
static func pop(c: Control) -> void:
	var t := _start(c)
	if t == null:
		return
	c.modulate.a = 0.0
	c.offset_transform_scale = Vector2(0.96, 0.96)
	t.set_parallel()
	t.tween_property(c, "modulate:a", 1.0, QUICK)
	t.tween_property(c, "offset_transform_scale", Vector2.ONE, QUICK)


## From where it stood (a global position) to where it stands now: a row that has moved to another list.
static func fly(c: Control, from: Vector2) -> void:
	var way := from - c.global_position
	if way.length() < 1.0:
		return
	var t := _start(c)
	if t == null:
		return
	c.offset_transform_position = way
	t.tween_property(c, "offset_transform_position", Vector2.ZERO, SLOW)


## Lifts while the mouse or the focus is on `by` (itself, or the button on it), and settles when they go.
static func lift(c: Control, by: Control = null) -> void:
	var from := by if by != null else c
	var to := func(up: float) -> void:
		if up > 0.0 and from is BaseButton and (from as BaseButton).disabled:
			return
		var t := _start(c)
		if t != null:
			t.tween_property(c, "offset_transform_position", Vector2(0, -up), QUICK)
	from.mouse_entered.connect(to.bind(3.0))
	from.mouse_exited.connect(to.bind(0.0))
	from.focus_entered.connect(to.bind(3.0))
	from.focus_exited.connect(to.bind(0.0))


## A move of `c` that takes the place of the one before it, which is finished first; null when nothing may move.
static func _start(c: Control) -> Tween:
	if c.has_meta("motion"):
		(c.get_meta("motion") as Tween).kill()
	c.modulate.a = 1.0
	if not allowed() or not c.is_inside_tree():
		c.offset_transform_position = Vector2.ZERO
		c.offset_transform_scale = Vector2.ONE
		return null
	c.offset_transform_enabled = true
	c.offset_transform_visual_only = true
	var t := c.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	c.set_meta("motion", t)
	return t
