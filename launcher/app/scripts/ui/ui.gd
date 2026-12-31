extends RefCounted
## The launcher's look: the shapes of Factorio's GUI in plain boxes, in Zenith's copper on soft dark greys, so nothing of
## Wube's is in the launcher. Its typeface is read from the player's own Factorio install when there is one (TitilliumWeb,
## as Zenith does), else Godot's.
##
## Pages build themselves from the helpers here, never with their own colours or sizes. No black, no white and no strong
## colour over a large area: tests/colours_test.gd says how far apart two colours may be, both ways. The light comes from
## above: what can be pressed or read stands out a little (raised.gd), what is written in or listed is let in.

const Raised := preload("res://scripts/ui/raised.gd")

const TEXT := Color8(221, 217, 211)
const CAPTION := Color8(229, 208, 178)  # headings
const MUTED := Color8(182, 178, 173)
const FAINT := Color8(144, 140, 136)  # of what can't be pressed
const GOOD := Color8(154, 201, 157)
const WARN := Color8(224, 194, 128)
const BAD := Color8(233, 165, 159)
const LINK := Color8(150, 188, 217)
const CODE := Color8(204, 216, 204)
const CODE_WORD := Color8(226, 204, 160)
const DARK := Color8(28, 30, 28)  # on a green or red button
const ACCENT := Color8(214, 168, 114)  # small things only: a switch that is on, a dot, a ring, an edge
const DOT := 8.0  # px across
const ON_MARK := Color8(242, 226, 202)  # on "mark", what is chosen
const WHOLE := Color8(255, 255, 255)  # a picture as it is
const NOT_YET := Color8(255, 255, 255, 56)  # and that of something a world hasn't got to
const BACK := Color8(38, 37, 38)
const LIT := Color8(49, 46, 45)  # the page at its top
const LIT_SIDE := Color8(59, 56, 54)  # the list of pages at its top
const GLOW := Color8(214, 160, 104, 26)
const FIELD := Color8(33, 32, 33)
const EDGE := Color8(70, 68, 68)
const SHADOW := Color8(10, 9, 9, 92)
const SHADE := Color8(24, 23, 25, 158)  # over the page behind a dialog
const FOUND := Color8(77, 66, 50)  # behind words that were searched for
## The Guide's figures (guide_figure.gd), by the names the pages use in docs/systems.
const FIGURE := {"fg": TEXT, "muted": MUTED, "accent": LINK, "accent2": ACCENT, "ok": GOOD, "warn": WARN,
	"panel": Color8(56, 54, 54), "line": Color8(98, 95, 93), "code": Color8(66, 64, 64), "tint": Color8(58, 68, 79), "bg": FIELD}

const SMALL := 13
const BODY := 15
const LEAD := 18
const HEAD := 22
const TITLE := 28
const GRAND := 36  # the world on the home page

## For every dialog that removes something: on Windows Godot deletes what the recycle bin can't take, without asking. On
## Linux it moves it to the trash of the home folder then.
static var BIN_NOTE := bin_note()

const GAP := 8
const PAD := 12
const BESIDE := 18  # px beside a page, for its scroll bar

## A tall box has nearly one colour: a few greys over many px show as bands.
## name -> [top, bottom, border, border width, corner radius, line along the top (light, or shade below 0), shadow in px]
const BOXES := {
	"window": [BACK, BACK, BACK, 0, 0, 0.0, 0],
	"side": [Color8(47, 45, 45), Color8(47, 45, 45), EDGE, 0, 0, 0.0, 16],
	"frame": [Color8(51, 49, 49), Color8(46, 45, 46), Color8(64, 62, 62), 1, 6, 0.05, 6],
	"dialog": [Color8(57, 54, 53), Color8(46, 45, 46), Color8(88, 80, 73), 1, 9, 0.08, 28],
	"deep": [Color8(33, 32, 33), Color8(33, 32, 33), Color8(56, 54, 55), 1, 6, -0.25, 0],
	"card": [Color8(62, 60, 60), Color8(51, 50, 51), Color8(74, 71, 71), 1, 7, 0.07, 5],
	"card_hover": [Color8(67, 63, 60), Color8(59, 55, 52), Color8(150, 120, 84), 1, 7, 0.1, 11],
	"card_off": [Color8(44, 43, 44), Color8(42, 41, 42), Color8(60, 58, 58), 1, 7, 0.0, 0],
	"card_selected": [Color8(78, 66, 52), Color8(65, 55, 44), Color8(150, 120, 84), 1, 7, 0.09, 6],
	"thumb": [Color8(38, 37, 38), Color8(38, 37, 38), Color8(78, 75, 75), 1, 4, 0.0, 0],
	"note": [Color8(66, 56, 44), Color8(55, 48, 39), Color8(116, 95, 66), 1, 7, 0.07, 5],
	"stage": [Color8(58, 51, 46), Color8(41, 39, 39), Color8(78, 69, 61), 1, 10, 0.08, 0],
	"picture": [Color8(33, 32, 33), Color8(33, 32, 33), Color8(150, 120, 84), 2, 6, 0.0, 5],
	"mark": [Color8(110, 88, 62), Color8(88, 71, 52), Color8(128, 103, 74), 1, 5, 0.1, 0],
	"tile": [Color8(118, 92, 64), Color8(84, 68, 50), Color8(142, 114, 80), 1, 10, 0.14, 5],
	"chip": [Color8(38, 37, 38), Color8(45, 43, 43), Color8(70, 66, 63), 1, 8, -0.16, 0],
	"key": [Color8(69, 66, 65), Color8(56, 54, 54), Color8(116, 110, 105), 1, 5, 0.14, 0],
}
const PADS := {"stage": 24, "picture": 2, "dialog": 20, "tile": 11, "chip": 9, "thumb": 1}  # others: PAD
## button kind -> [normal, hover, pressed, disabled (each its top and bottom), border, text, text when hovered]
const BUTTONS := {
	"normal": [[Color8(88, 86, 86), Color8(68, 67, 68)], [Color8(108, 94, 78), Color8(86, 75, 62)], [Color8(86, 69, 50), Color8(102, 81, 57)],
		[Color8(54, 53, 54), Color8(49, 48, 49)], Color8(100, 96, 95), TEXT, ON_MARK],
	"go": [[Color8(132, 178, 133), Color8(102, 148, 105)], [Color8(146, 189, 146), Color8(118, 164, 120)], [Color8(100, 145, 103), Color8(112, 156, 114)],
		[Color8(58, 66, 59), Color8(51, 58, 52)], Color8(104, 142, 106), DARK, DARK],
	"danger": [[Color8(212, 138, 131), Color8(190, 116, 110)], [Color8(220, 152, 146), Color8(202, 130, 124)], [Color8(190, 116, 110), Color8(200, 126, 120)],
		[Color8(74, 59, 59), Color8(66, 53, 53)], Color8(160, 104, 99), DARK, DARK],
	"dark": [[Color8(55, 53, 53), Color8(44, 43, 44)], [Color8(108, 94, 78), Color8(86, 75, 62)], [Color8(86, 69, 50), Color8(102, 81, 57)],
		[Color8(46, 45, 46), Color8(43, 42, 43)], Color8(78, 75, 75), TEXT, ON_MARK],
}

static var _regular: Font = null
static var _bold: Font = null
static var _mono: Font = null


static func box(name: String, pad_x := PAD, pad_y := PAD) -> StyleBox:
	var b: Array = BOXES[name]
	return _raised(b[0], b[1], b[2], b[3], b[4], b[5], b[6], pad_x, pad_y)


## The box of what is chosen: with a short bar at its left, so that it isn't told by its colour alone.
static func chosen(name: String, pad_x := PAD, pad_y := PAD) -> StyleBox:
	var r := box(name, pad_x, pad_y)
	r.set("bar", _flat(ACCENT, ACCENT, 0, 2, 0, 0))
	return r


static func _raised(top: Color, bottom: Color, border: Color, width: int, radius: int, line: float, shadow: int, pad_x: int, pad_y: int) -> StyleBox:
	var f := _flat(top.lerp(bottom, 0.5), border, width, radius, 0, 0)
	if shadow > 0:
		f.shadow_color = SHADOW
		f.shadow_size = shadow
		f.shadow_offset = Vector2(0, roundf(shadow * 0.4))
	if top == bottom and line == 0.0:
		_pad(f, pad_x, pad_y)
		return f
	var r := Raised.new()
	r.flat = f
	r.from = top
	r.to = bottom
	r.line = Color(1, 1, 1, line) if line > 0.0 else Color(0, 0, 0, -line)
	_pad(r, pad_x, pad_y)
	return r


static func _pad(s: StyleBox, x: int, y: int) -> void:
	s.content_margin_left = x
	s.content_margin_right = x
	s.content_margin_top = y
	s.content_margin_bottom = y


static func _flat(back: Color, border: Color, width: int, radius: int, pad_x: int, pad_y: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = back
	s.border_color = border
	s.set_border_width_all(width)
	s.set_corner_radius_all(radius)
	_pad(s, pad_x, pad_y)
	return s


static func bin_note(system := OS.get_name()) -> String:
	return "Where there is no recycle bin (a network or USB drive), or it doesn't fit in it, it is deleted for good." if system == "Windows" \
		else "It takes up room on the disk until you empty the bin."


static func bold() -> Font:
	return _bold


## Every letter as wide as the next: for code and logs.
static func mono() -> Font:
	if _mono == null:
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["Consolas", "Cascadia Mono", "Menlo", "DejaVu Sans Mono", "Liberation Mono", "monospace"])
		_mono = f
	return _mono


## `font_dir`: Factorio's data/core/fonts, or "".
static func theme(font_dir := "") -> Theme:
	_regular = _font_file(font_dir, "TitilliumWeb-Regular.ttf")
	_bold = _font_file(font_dir, "TitilliumWeb-Bold.ttf")
	if _regular == null or _bold == null:
		_regular = ThemeDB.fallback_font
		var thick := FontVariation.new()
		thick.base_font = _regular
		thick.variation_embolden = 0.7
		_bold = thick
	var t := Theme.new()
	t.default_font = _regular
	t.default_font_size = BODY
	for kind: String in BUTTONS:
		_button_style(t, "Button" if kind == "normal" else "Button_" + kind, BUTTONS[kind])
	_button_style(t, "Button_side", BUTTONS["normal"], 9)  # two beside each other in the list of pages: Godot's font, there until Factorio's is found, is wider
	_nav_style(t)
	t.set_stylebox("panel", "PanelContainer", box("frame"))
	for name: String in BOXES:
		t.set_type_variation("Panel_" + name, "PanelContainer")
		var pad: int = PADS.get(name, PAD)
		t.set_stylebox("panel", "Panel_" + name, chosen(name, pad, pad) if name == "card_selected" else box(name, pad, pad))
	t.set_color("font_color", "Label", TEXT)
	t.set_type_variation("IconLink", "Button")  # an icon on nothing, with a tile behind it under the mouse
	for state: String in ["normal", "hover", "pressed", "disabled", "hover_pressed"]:
		t.set_stylebox(state, "IconLink", StyleBoxEmpty.new() if state in ["normal", "disabled"] else _flat(BOXES["card_hover"][0], EDGE, 0, 6, 0, 0))
	t.set_type_variation("CardButton", "Button")
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		t.set_stylebox(state, "CardButton", StyleBoxEmpty.new())
	var ring := _flat(Color(0, 0, 0, 0), ACCENT, 2, 7, 0, 0)
	ring.set_expand_margin_all(PAD)
	t.set_stylebox("focus", "CardButton", ring)
	t.set_type_variation("CardWhole", "CardButton")  # open_card()'s, which goes to the card's edges
	t.set_stylebox("focus", "CardWhole", _flat(Color(0, 0, 0, 0), ACCENT, 2, 7, 0, 0))
	_field_style(t)
	var tip := _raised(Color8(44, 42, 42), Color8(35, 34, 35), Color8(92, 84, 78), 1, 6, 0.06, 8, 10, 7)
	t.set_stylebox("panel", "TooltipPanel", tip)
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_font_size("font_size", "TooltipLabel", SMALL)
	t.set_stylebox("background", "ProgressBar", _flat(FIELD, EDGE, 1, 5, 0, 0))
	t.set_stylebox("fill", "ProgressBar", _raised(BUTTONS["go"][0][0], BUTTONS["go"][0][1], BUTTONS["go"][4], 1, 5, 0.2, 0, 0, 0))
	t.set_stylebox("normal", "RichTextLabel", StyleBoxEmpty.new())
	t.set_color("default_color", "RichTextLabel", TEXT)
	t.set_font("normal_font", "RichTextLabel", _regular)
	t.set_font("bold_font", "RichTextLabel", _bold)
	t.set_constant("line_separation", "RichTextLabel", 3)
	t.set_stylebox("separator", "HSeparator", _flat(EDGE, EDGE, 0, 0, 0, 1))
	for bar in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", bar, _flat(Color8(43, 42, 43), EDGE, 0, 5, 5, 5))
		t.set_stylebox("grabber", bar, _flat(Color8(98, 96, 97), EDGE, 0, 5, 5, 5))
		t.set_stylebox("grabber_highlight", bar, _flat(Color8(150, 120, 84), EDGE, 0, 5, 5, 5))
		t.set_stylebox("grabber_pressed", bar, _flat(ACCENT, EDGE, 0, 5, 5, 5))
	t.set_constant("separation", "VBoxContainer", GAP)
	t.set_constant("separation", "HBoxContainer", GAP)
	return t


static func _font_file(dir: String, file: String) -> Font:
	if dir == "" or not FileAccess.file_exists(dir.path_join(file)):
		return null
	var f := FontFile.new()
	if f.load_dynamic_font(dir.path_join(file)) != OK:
		return null
	f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_ONE_QUARTER  # whole pixels make small text's gaps uneven
	f.hinting = TextServer.HINTING_NONE
	return f


## Lets go of the fonts at the end, or Godot reports them as leaked.
static func release() -> void:
	_regular = null
	_bold = null
	_mono = null


static func _button_style(t: Theme, type: String, c: Array, pad := 14) -> void:
	if type.begins_with("Button_"):
		t.set_type_variation(type, "Button")
	t.set_stylebox("normal", type, _raised(c[0][0], c[0][1], c[4], 1, 5, 0.12, 3, pad, 6))
	t.set_stylebox("hover", type, _raised(c[1][0], c[1][1], c[4].lerp(ACCENT, 0.35), 1, 5, 0.16, 5, pad, 6))
	for state in ["pressed", "hover_pressed"]:
		t.set_stylebox(state, type, _raised(c[2][0], c[2][1], c[4], 1, 5, -0.2, 0, pad, 6))
	t.set_stylebox("disabled", type, _raised(c[3][0], c[3][1], EDGE, 1, 5, 0.0, 0, pad, 6))
	var ring := _flat(Color(0, 0, 0, 0), ACCENT if type != "Button_go" and type != "Button_danger" else CAPTION, 2, 5, pad, 6)
	t.set_stylebox("focus", type, ring)
	t.set_font("font", type, _bold)
	t.set_color("font_color", type, c[5])
	t.set_color("font_focus_color", type, c[5])
	for state in ["font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		t.set_color(state, type, c[6])
	t.set_color("font_disabled_color", type, FAINT)


## The soft glow round something new in the side bar; light_up() says how strong, 0 to 1.
static func halo() -> StyleBoxFlat:
	var s := _flat(Color(ACCENT, 0.0), Color(ACCENT, 0.0), 1, 5, 0, 0)
	s.shadow_size = 8
	s.shadow_color = Color(ACCENT, 0.0)
	return s


static func light_up(s: StyleBoxFlat, how: float) -> void:
	s.bg_color.a = 0.12 * how
	s.border_color.a = 0.8 * how
	s.shadow_color.a = 0.25 * how


## A page's name in the sidebar ("NavPage"), a tab ("Nav") and one of a list (item.gd).
static func _nav_style(t: Theme) -> void:
	t.set_type_variation("Item", "Button")
	for s: Array in [["normal", box("card", 12, 7)], ["hover", box("card_hover", 12, 7)], ["pressed", chosen("mark", 12, 7)],
			["hover_pressed", chosen("mark", 12, 7)], ["disabled", box("card_off", 12, 7)], ["focus", _flat(Color(0, 0, 0, 0), ACCENT, 2, 7, 12, 7)]]:
		(s[1] as StyleBox).content_margin_left = 16  # beside the bar
		t.set_stylebox(s[0], "Item", s[1])
	_nav_type(t, "Nav")
	_nav_type(t, "NavPage")
	for state in ["pressed", "hover_pressed"]:  # ui/nav.gd draws the mark
		t.set_stylebox(state, "NavPage", _flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 5, 14, 6))
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus"]:  # all pages fit in the smallest window
		_pad(t.get_stylebox(state, "NavPage"), 14, 4)
	t.set_constant("icon_max_width", "NavPage", 20)
	t.set_constant("h_separation", "NavPage", 11)
	for state in ["icon_normal_color", "icon_focus_color"]:
		t.set_color(state, "NavPage", MUTED)
	t.set_color("icon_hover_color", "NavPage", CAPTION)
	for state in ["icon_pressed_color", "icon_hover_pressed_color"]:
		t.set_color(state, "NavPage", ON_MARK)


static func _nav_type(t: Theme, type: String) -> void:
	t.set_type_variation(type, "Button")
	for state in ["normal", "disabled"]:
		t.set_stylebox(state, type, _flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 2, 14, 6))
	t.set_stylebox("hover", type, _flat(BOXES["card_hover"][1], EDGE, 0, 5, 14, 6))
	t.set_stylebox("pressed", type, box("mark", 14, 6))
	t.set_stylebox("hover_pressed", type, box("mark", 14, 6))
	t.set_stylebox("focus", type, _flat(Color(0, 0, 0, 0), ACCENT, 1, 5, 14, 6))
	t.set_font("font", type, _bold)
	t.set_font_size("font_size", type, 16)
	t.set_color("font_disabled_color", type, FAINT)
	for state in ["font_color", "font_focus_color", "font_hover_color"]:
		t.set_color(state, type, TEXT)
	for state in ["font_pressed_color", "font_hover_pressed_color"]:
		t.set_color(state, type, ON_MARK)


static func _field_style(t: Theme) -> void:
	for type in ["LineEdit", "TextEdit"]:
		for f: Array in [["normal", Color8(82, 78, 79)], ["focus", ACCENT]]:
			t.set_stylebox(f[0], type, _raised(Color8(31, 30, 31), Color8(36, 35, 36), f[1], 1, 5, -0.25, 0, 10, 5))
		t.set_stylebox("read_only", type, _flat(BOXES["frame"][1], EDGE, 1, 5, 10, 5))
		t.set_color("font_color", type, TEXT)
		t.set_color("font_placeholder_color", type, FAINT)
		t.set_color("font_readonly_color", type, MUTED)
		t.set_color("caret_color", type, TEXT)
		t.set_color("selection_color", type, BOXES["mark"][0])
		t.set_color("font_selected_color", type, ON_MARK)
	_button_style(t, "OptionButton", BUTTONS["normal"])
	t.set_stylebox("panel", "PopupMenu", _flat(BOXES["frame"][0], Color8(88, 80, 73), 1, 0, 4, 4))  # a window of its own, square
	t.set_stylebox("hover", "PopupMenu", _flat(BOXES["mark"][1], EDGE, 0, 4, 4, 2))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", ON_MARK)
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		t.set_color(state, "CheckBox", TEXT)
		t.set_color(state, "CheckButton", TEXT)
	# A switch or a tick is its own sign: without these they get a button's box behind them.
	for type in ["CheckBox", "CheckButton"]:
		for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			t.set_stylebox(state, type, _flat(Color(1, 1, 1, 0.06 if state.begins_with("hover") else 0.0), Color(0, 0, 0, 0), 0, 3, 6, 4))
		t.set_stylebox("focus", type, _flat(Color(0, 0, 0, 0), ACCENT, 2, 3, 6, 4))
	# A see-through white: the track past the handle shows on a card and on a "deep" box alike, which is as dark as a field.
	t.set_stylebox("slider", "HSlider", _flat(Color(1, 1, 1, 0.12), EDGE, 0, 2, 0, 2))
	for state in ["grabber_area", "grabber_area_highlight"]:
		t.set_stylebox(state, "HSlider", _flat(Color8(150, 120, 84), EDGE, 0, 2, 0, 2))
	t.set_stylebox("panel", "ItemList", box("deep", 4, 4))
	t.set_stylebox("focus", "ItemList", _flat(Color(0, 0, 0, 0), ACCENT, 1, 6, 4, 4))
	t.set_stylebox("hovered", "ItemList", _flat(BOXES["card_hover"][1], EDGE, 0, 4, 0, 0))
	for state in ["selected", "selected_focus", "hovered_selected", "hovered_selected_focus"]:
		t.set_stylebox(state, "ItemList", box("mark", 0, 0))
	for state in ["cursor", "cursor_unfocused"]:
		t.set_stylebox(state, "ItemList", StyleBoxEmpty.new())
	for state in ["font_color", "font_hovered_color"]:
		t.set_color(state, "ItemList", TEXT)
	for state in ["font_selected_color", "font_hovered_selected_color"]:
		t.set_color(state, "ItemList", ON_MARK)
	t.set_type_variation("Rows", "ItemList")  # one with a card behind each row (rows.gd), which has the colours
	var ground := StyleBoxEmpty.new()
	_pad(ground, 6, 4)
	ground.content_margin_right = 12
	t.set_constant("scrollbar_margin_right", "Rows", 2)
	t.set_constant("scrollbar_h_separation", "Rows", 12)  # a row ends this far from the bar, its card a little nearer
	t.set_stylebox("panel", "Rows", ground)
	for state in ["hovered", "selected", "selected_focus", "hovered_selected", "hovered_selected_focus"]:
		t.set_stylebox(state, "Rows", StyleBoxEmpty.new())
	t.set_constant("h_separation", "Rows", 22)
	t.set_constant("v_separation", "Rows", 10)
	t.set_constant("icon_margin", "Rows", 8)
	t.set_color("selection_color", "RichTextLabel", BOXES["mark"][0])
	t.set_color("font_selected_color", "RichTextLabel", ON_MARK)
	t.set_color("button_checked_color", "CheckButton", ACCENT)
	t.set_color("checkbox_checked_color", "CheckBox", ACCENT)
	for s: Array in [["unchecked", MUTED], ["unchecked_disabled", FAINT.lerp(MUTED, 0.3)]]:
		t.set_icon(s[0], "CheckBox", _off_mark(false, s[1]))
		t.set_icon(s[0], "CheckButton", _off_mark(true, s[1]))


## A box without its tick, or a switch that is off, as large as Godot's own: those have no edge and can't be seen here.
static func _off_mark(switch: bool, color: Color) -> Texture2D:
	var wide := 32 if switch else 16
	var knob := "<circle cx=\"8\" cy=\"8\" r=\"3.75\" fill=\"#%s\"/>" % color.to_html(false) if switch else ""
	return DPITexture.create_from_string("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"%d\" height=\"16\"><rect x=\"1.75\" y=\"1.75\" width=\"%.1f\" height=\"12.5\" rx=\"%s\" fill=\"#%s\" stroke=\"#%s\" stroke-width=\"1.5\"/>%s</svg>" % [
		wide, wide - 3.5, "6.25" if switch else "2.5", FIELD.to_html(false), color.to_html(false), knob])


# --- pieces --------------------------------------------------------------------------------------------------------

static func label(text: String, size := BODY, color := TEXT, wrap := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


## A line that goes on to a second one instead of being wider than `most`, for a row that gives each only what it needs.
static func short_line(text: String, size: int, color: Color, most := 230.0) -> Label:
	var l := label(text, size, color)
	var font: Font = _regular if _regular != null else ThemeDB.fallback_font
	if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > most:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = most
	return l


## The name of one of a list.
static func title(text: String) -> Label:
	var l := label(text)
	l.add_theme_font_override("font", _bold)
	return l


static func heading(text: String, size := HEAD) -> Label:
	var l := label(text, size, CAPTION)
	l.add_theme_font_override("font", _bold)
	return l


## kind: "normal", "go" (green), "danger" (red), "dark".
static func button(text: String, action: Callable, kind := "normal", tip := "") -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	if kind != "normal":
		b.theme_type_variation = "Button_" + kind
	b.pressed.connect(action)
	return b


## A card that is a button as a whole. What is on it lets the mouse through; `name` is what a screen reader says.
static func card_button(content: Control, action: Callable, name: String, tip := "") -> PanelContainer:
	var p := panel("card", content)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for c: Control in content.find_children("*", "Control", true, false):
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var b := Button.new()
	b.theme_type_variation = "CardButton"
	b.accessibility_name = name
	b.tooltip_text = tip
	b.pressed.connect(action)
	p.add_child(b)
	var look := func(on: bool) -> void: p.theme_type_variation = "Panel_card_hover" if on and not b.disabled else "Panel_card"
	b.mouse_entered.connect(look.bind(true))
	b.mouse_exited.connect(look.bind(false))
	return p


## A card that does something wherever it is pressed, but for the buttons and links on it, which do what they say. The
## Button for the whole card is its first child.
static func open_card(content: Control, action: Callable, name: String) -> PanelContainer:
	var p := PanelContainer.new()
	var rest := box("card", 0, 0)
	var lit := box("card_hover", 0, 0)
	p.add_theme_stylebox_override("panel", rest)
	var b := Button.new()
	b.theme_type_variation = "CardWhole"
	b.accessibility_name = name
	b.pressed.connect(action)
	b.mouse_entered.connect(func() -> void: p.add_theme_stylebox_override("panel", lit))
	b.mouse_exited.connect(func() -> void: p.add_theme_stylebox_override("panel", rest))
	p.add_child(b)
	var room := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		room.add_theme_constant_override("margin_" + side, PAD)
	room.add_child(content)
	p.add_child(room)
	for c: Control in [room, content] + content.find_children("*", "Control", true, false):
		if not c is BaseButton:
			c.mouse_filter = Control.MOUSE_FILTER_IGNORE  # the press goes on to the card's button behind it
	return p


## Whether a card_button() can be pressed; `why` not is its tooltip, "" when it can.
static func card_off(card: PanelContainer, why: String) -> void:
	var b := card.get_child(-1) as Button
	b.disabled = why != ""
	b.tooltip_text = why
	(card.get_child(0) as Control).modulate.a = 0.45 if why != "" else 1.0


## A box from BOXES holding `content`.
static func panel(name: String, content: Control = null) -> PanelContainer:
	var p := PanelContainer.new()
	p.theme_type_variation = "Panel_" + name
	if content != null:
		p.add_child(content)
	return p


## One of our small pictures on a raised copper tile, or on a "chip" that is let in.
static func tile(name: String, kind := "tile") -> PanelContainer:
	var p := panel(kind, icon(name, 24, ON_MARK if kind == "tile" else ACCENT))
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


## A heading over a part of a page, with a line after it that runs out.
static func section(text: String) -> Label:
	var l := heading(text)
	l.draw.connect(func() -> void:
		var from := l.get_theme_font("font").get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.get_theme_font_size("font_size")).x + 14.0
		var y := roundf(l.size.y * 0.5) + 1.0
		if from < l.size.x - 20.0:
			l.draw_polygon([Vector2(from, y), Vector2(l.size.x, y), Vector2(l.size.x, y + 1.0), Vector2(from, y + 1.0)],
				[Color(ACCENT, 0.5), Color(ACCENT, 0.0), Color(ACCENT, 0.0), Color(ACCENT, 0.5)]))
	return l


## Lets the buttons of `row` into the page as one strip, for tabs. Only drawn: they stand where they stood.
static func strip(tabs: Container) -> void:
	var look := box("deep", 0, 0)
	tabs.draw.connect(func() -> void:
		var all := Rect2()
		for b in tabs.get_children():
			if b is Button and (b as Button).visible:
				all = (b as Button).get_rect() if all.size == Vector2.ZERO else all.merge((b as Button).get_rect())
		if all.size != Vector2.ZERO:
			tabs.draw_style_box(look, all))
	tabs.sort_children.connect(tabs.queue_redraw)


## How many of something bad or doubtful there are.
static func count(number: int, color: Color) -> Label:
	return badge(str(number) if number < 1000 else "999+", color)


## A word or a number as a small filled mark.
## The dot of what is new, as at a page's name (nav.gd).
static func dot() -> Panel:
	var p := Panel.new()
	p.custom_minimum_size = Vector2(DOT, DOT)
	p.add_theme_stylebox_override("panel", _flat(ACCENT, ACCENT, 0, int(DOT * 0.5), 0, 0))
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


static func badge(text: String, color: Color) -> Label:
	var l := label(text, SMALL, DARK)
	l.add_theme_font_override("font", _bold)
	l.add_theme_stylebox_override("normal", _flat(color, color, 0, 7, 6, 0))
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Only the border of a box.
static func rim(name: String) -> StyleBox:
	var line := _flat(Color(0, 0, 0, 0), BOXES[name][2], BOXES[name][3], BOXES[name][4], 0, 0)
	line.draw_center = false
	return line


## A thin line round a control whose own ground is as dark as the page; above all that is in it.
static func edge(of: Control) -> void:
	var line := rim("frame") as StyleBoxFlat
	line.set_corner_radius_all(0)
	var p := Panel.new()
	p.add_theme_stylebox_override("panel", line)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.set_anchors_preset(Control.PRESET_FULL_RECT)
	of.add_child(p, false, Node.INTERNAL_MODE_BACK)


static func row(children: Array = [], gap := GAP) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", gap)
	for c: Control in children:
		h.add_child(c)
	return h


static func column(children: Array = [], gap := GAP) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", gap)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for c: Control in children:
		v.add_child(c)
	return v


## One of our own small pictures (assets/pages/), in the text's colour.
static func icon(name: String, side: float, color := CAPTION) -> TextureRect:
	var r := TextureRect.new()
	r.texture = load("res://assets/pages/%s.svg" % name)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	r.custom_minimum_size = Vector2(side, side)
	r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r.modulate = color
	return r


static func spacer() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## A list that scrolls: [the ScrollContainer to add, the VBoxContainer to fill].
static func scroll_list(gap := GAP) -> Array:
	var s := ScrollContainer.new()
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var m := MarginContainer.new()
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.add_theme_constant_override("margin_right", GAP)
	var v := column([], gap)
	m.add_child(v)
	s.add_child(m)
	return [s, v]


## The same for a list that is as wide as its page: its cards end where the header's buttons do, with a scroll bar or
## without, because the bar stands in the room beside the page (main.gd leaves BESIDE px there).
static func page_list(gap := GAP) -> Array:
	var made := scroll_list(gap)
	var s: ScrollContainer = made[0]
	var m := s.get_child(0) as MarginContainer
	var bar := s.get_v_scroll_bar()
	var room := func() -> void: m.add_theme_constant_override("margin_right", BESIDE - (int(bar.get_combined_minimum_size().x) if bar.visible else 0))
	var widen := func() -> void:
		var of := s.get_parent() as Control
		if of != null:
			s.size.x = of.size.x - s.position.x + BESIDE
	room.call()
	bar.visibility_changed.connect(room)
	s.tree_entered.connect(func() -> void: (s.get_parent() as Container).sort_children.connect(widen), CONNECT_ONE_SHOT)
	return made


static func clear(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()


## A sentence in a tinted box: what is wrong or worth knowing, with an optional button.
static func note(text: String, action: Button = null) -> PanelContainer:
	var r := row([label(text, BODY, CAPTION, true)])
	if action != null:
		action.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		r.add_child(action)
	return panel("note", r)


## The middle of an empty list: what would be here and how to get it, under a page's picture (icon()).
static func empty(text: String, picture := "") -> Label:
	var l := label(text, LEAD, MUTED, true)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.size_flags_vertical = Control.SIZE_EXPAND_FILL
	l.custom_minimum_size.y = 160
	if picture != "":
		var over := StyleBoxEmpty.new()
		over.content_margin_top = 100
		l.add_theme_stylebox_override("normal", over)
		l.custom_minimum_size.y = 260
		var i := icon(picture, 64, Color(MUTED, 0.45))
		i.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.add_child(i)
		i.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
		i.position.y -= 28.0
	return l


static func size_text(bytes: int) -> String:
	if bytes < 1024 * 1024:
		return "%d KB" % maxi(1, bytes / 1024)
	if bytes < 1024 * 1024 * 1024:
		return "%.1f MB" % (bytes / 1048576.0)
	return "%.2f GB" % (bytes / 1073741824.0)


## "Today 14:05", "Yesterday 09:12", "12 Dec 2026" (local time).
## `clock_too`: "12 Dec 14:05", with the year when it is another one.
static func when_text(unix: int, clock_too := false) -> String:
	if unix <= 0:
		return ""
	var bias := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var local := unix + bias
	var days := (int(Time.get_unix_time_from_system()) + bias) / 86400 - local / 86400
	var clock := Time.get_time_string_from_unix_time(local).left(5)
	if days == 0:
		return "Today " + clock
	if days == 1:
		return "Yesterday " + clock
	var d := Time.get_date_dict_from_unix_time(local)
	var day := "%d %s" % [d["day"], ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][int(d["month"]) - 1]]
	if clock_too and int(d["year"]) == int(Time.get_date_dict_from_system()["year"]):
		return day + " " + clock
	return "%s %d" % [day, d["year"]] + (" " + clock if clock_too else "")
