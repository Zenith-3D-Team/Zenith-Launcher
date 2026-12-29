extends Control
## What the pages stand on: a little light from above, a warm glow in one corner and Zenith's gear, hardly there, in the
## other. It is drawn once and then costs nothing.

const Ui := preload("res://scripts/ui/ui.gd")
const GLOW := preload("res://assets/glow.tres")
const Gear := preload("res://scripts/ui/gear.gd")

const HIGH := 384  # px the light reaches down
const GEAR_SIDE := 520.0
const GEAR_TONE := Color(1, 1, 1, 0.05)
## Which of 8 x 8 neighbours is lighter first (Bayer's order): so few steps of grey would show as bands without it.
const ORDER := [0, 32, 8, 40, 2, 34, 10, 42, 48, 16, 56, 24, 50, 18, 58, 26, 12, 44, 4, 36, 14, 46, 6, 38, 60, 28, 52, 20, 62, 30, 54, 22,
	3, 35, 11, 43, 1, 33, 9, 41, 51, 19, 59, 27, 49, 17, 57, 25, 15, 47, 7, 39, 13, 45, 5, 37, 63, 31, 55, 23, 61, 29, 53, 21]

var _light := light(Ui.LIT, Ui.BACK)
var _picture := Gear.picture()


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	clip_contents = true


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Ui.BACK)
	lay(self, _light, size.x)
	draw_texture_rect(GLOW, Rect2(size.x - 620.0, -420.0, 1000.0, 760.0), false, Ui.GLOW)
	Gear.draw(self, _picture, size - Vector2(GEAR_SIDE, GEAR_SIDE) * 0.12, GEAR_SIDE, 0.0, GEAR_TONE)


## Over the top of `on`, as wide as `wide`.
static func lay(on: CanvasItem, picture: Texture2D, wide: float) -> void:
	on.draw_texture_rect(picture, Rect2(0, 0, wide, picture.get_height()), true)


## From `top` to `bottom` over HIGH px, 8 px wide, to be laid side by side.
static func light(top: Color, bottom: Color) -> ImageTexture:
	var bytes := PackedByteArray()
	bytes.resize(8 * HIGH * 3)
	var a := [top.r8, top.g8, top.b8]
	var b := [bottom.r8, bottom.g8, bottom.b8]
	var at := 0
	for y in HIGH:
		var way := smoothstep(0.0, 1.0, (y + 0.5) / HIGH)
		var row := [lerpf(a[0], b[0], way), lerpf(a[1], b[1], way), lerpf(a[2], b[2], way)]
		for x in 8:
			var more := (int(ORDER[(y % 8) * 8 + x]) + 0.5) / 64.0
			for i in 3:
				bytes[at] = int(row[i] + more)
				at += 1
	return ImageTexture.create_from_image(Image.create_from_data(8, HIGH, false, Image.FORMAT_RGB8, bytes))
