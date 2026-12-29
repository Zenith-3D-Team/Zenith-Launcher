extends StyleBox
## A box with some depth: shaded from top to bottom, a thin line of light along its top (or of shade, for something
## that is let in), a soft shadow, and a short bar at the left of what is chosen. Made by ui.gd, which has the colours. Drawn from plain shapes, so there is no picture
## to load and it is sharp at every size.

const ROUND := 5  # points to a corner

@export var flat: StyleBoxFlat  # its shadow, border and corners
@export var from := Color.BLACK  # at the top
@export var to := Color.BLACK
@export var line := Color(0, 0, 0, 0)
@export var bar: StyleBoxFlat = null


func _draw(item: RID, rect: Rect2) -> void:
	flat.draw(item, rect)
	var edge := maxf(1.0, flat.border_width_top)  # Godot smooths the outermost row of `flat`, nothing smooths this
	var inner := rect.grow(-edge)
	if inner.size.x < 2.0 or inner.size.y < 2.0:
		return
	var corner := clampf(flat.corner_radius_top_left - edge, 0.0, minf(inner.size.x, inner.size.y) * 0.5 - 0.25)  # no point twice
	var points := outline(inner, corner)
	var colours := PackedColorArray()
	for p in points:
		colours.append(from.lerp(to, clampf((p.y - inner.position.y) / inner.size.y, 0.0, 1.0)))
	RenderingServer.canvas_item_add_polygon(item, points, colours)
	if line.a > 0.0:
		RenderingServer.canvas_item_add_rect(item, Rect2(inner.position.x + corner, inner.position.y, inner.size.x - corner * 2.0, 1.0), line)
	if bar != null:
		bar.draw(item, bar_in(rect))


static func bar_in(r: Rect2) -> Rect2:
	return Rect2(r.position + Vector2(3, 8), Vector2(3, maxf(3.0, r.size.y - 16.0)))


## `r` with round corners, clockwise from the left end of its top.
static func outline(r: Rect2, corner: float) -> PackedVector2Array:
	if corner < 0.5:
		return PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	var out := PackedVector2Array()
	var middles := [Vector2(r.end.x - corner, r.position.y + corner), r.end - Vector2(corner, corner),
		Vector2(r.position.x + corner, r.end.y - corner), r.position + Vector2(corner, corner)]
	for i in 4:
		for n in ROUND:
			out.append((middles[i] as Vector2) + Vector2.from_angle(-PI * 0.5 + (i + n / float(ROUND - 1)) * PI * 0.5) * corner)
	return out
