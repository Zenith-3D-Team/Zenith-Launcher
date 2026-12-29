extends Control
## Where a video is on the News page: its picture, 16:9 and as large as fits over the text. Pressing it is `pressed`, and
## what that does here is in its tooltip (say). While the video plays, the player's own window lies exactly over `place`.

signal pressed

const SHAPE := 16.0 / 9.0
const TEXT_KEEPS := 110.0  # px of height for the text under it
const LEAST := 200.0  # YouTube's player may not be smaller

var video := ""  # its id, "" when there is none here
var url := ""
var _title := ""
var place := TextureButton.new()


func _init() -> void:
	visible = false
	place.ignore_texture_size = true
	place.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	place.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	place.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	place.pressed.connect(func() -> void: pressed.emit())
	add_child(place)
	resized.connect(_fit)


func _ready() -> void:
	(get_parent() as Control).resized.connect(_fit)
	for c in get_parent().get_children():  # the title over it can take more lines or fewer
		if c != self:
			(c as Control).minimum_size_changed.connect(_fit)


func show_video(id: String, address: String, picture: Texture2D, title := "") -> void:
	video = id
	url = address
	visible = id != ""
	place.texture_normal = picture
	_title = title
	_fit()


## `plays`: whether pressing it plays the video here. Else it opens in the browser.
func say(plays: bool) -> void:
	place.tooltip_text = "Play the video" if plays else "Watch on YouTube (opens in your browser)"
	place.accessibility_name = place.tooltip_text + (": " + _title if _title != "" else "")


func set_picture(picture: Texture2D) -> void:
	place.texture_normal = picture


func _fit() -> void:
	if not visible or not is_inside_tree():
		return
	var column := get_parent() as BoxContainer
	var gap := column.get_theme_constant("separation")
	var over := (column.get_child(0) as Control).get_combined_minimum_size().y
	var high := clampf(size.x / SHAPE, LEAST, maxf(LEAST, column.size.y - over - gap * 2 - TEXT_KEEPS))
	custom_minimum_size.y = floorf(high)
	var wide := minf(size.x, custom_minimum_size.y * SHAPE)
	place.size = Vector2(wide, minf(custom_minimum_size.y, wide / SHAPE)).floor()
	place.position = Vector2((size.x - place.size.x) / 2.0, 0.0).floor()
