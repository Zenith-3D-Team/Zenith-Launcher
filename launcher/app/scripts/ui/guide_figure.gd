extends Control
## A figure of one of Zenith's pages (tools/guide_pages.py made it from the page's SVG): its shapes in the launcher's
## colours, drawn anew for every size and scale, and its words in the launcher's own typeface.

const Ui := preload("res://scripts/ui/ui.gd")

const LARGEST := 1.15  # times its own size

var data := {}  # {w, h, svg, words: [[x, y, anchor 0 1 2, size, bold, colour, text]], alt}
var _shapes: DPITexture


func _init(figure := {}) -> void:
	data = figure
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	accessibility_name = str(data.get("alt", ""))
	_shapes = DPITexture.create_from_string(source(data))


## Its SVG as a file of its own.
static func source(of: Dictionary) -> String:
	var svg := str(of["svg"])
	var names := Ui.FIGURE.keys()
	names.sort_custom(func(a: String, b: String) -> bool: return a.length() > b.length())  # accent2 before accent
	for n: String in names:
		svg = svg.replace("$" + n, "#" + (Ui.FIGURE[n] as Color).to_html(false))
	return '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d">%s</svg>' % [of["w"], of["h"], of["w"], of["h"], svg]


## How much larger than it was drawn it stands here, and where its left edge is.
func fit() -> Array:
	var s := minf(LARGEST, size.x / float(data["w"]))
	return [s, floorf((size.x - float(data["w"]) * s) * 0.5)]


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and size.x > 60.0:
		var high := ceilf(float(data["h"]) * float(fit()[0]))
		if absf(custom_minimum_size.y - high) > 0.5:
			custom_minimum_size.y = high
		_shapes.set_size_override(Vector2i(ceili(float(data["w"]) * float(fit()[0])), int(high)))
		queue_redraw()


func _draw() -> void:
	var s: float = fit()[0]
	var left: float = fit()[1]
	draw_texture_rect(_shapes, Rect2(left, 0, float(data["w"]) * s, float(data["h"]) * s), false)
	words(self, data["words"], s, left)


static func words(on: Control, list: Array, s: float, left: float) -> void:
	for w: Array in list:
		var font := Ui.bold() if bool(w[4]) else on.get_theme_font("font", "Label")
		var points := maxi(9, roundi(float(w[3]) * s))
		var at := Vector2(left + float(w[0]) * s, float(w[1]) * s)
		at.x -= font.get_string_size(str(w[6]), HORIZONTAL_ALIGNMENT_LEFT, -1, points).x * 0.5 * float(w[2])
		on.draw_string(font, at, str(w[6]), HORIZONTAL_ALIGNMENT_LEFT, -1, points, Ui.FIGURE[str(w[5]).trim_prefix("$")])
