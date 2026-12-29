extends SceneTree
## The launcher's colours: easy to read and easy on the eyes. Text at least 4.5:1 on whatever it stands on, rings, icons and
## what can't be pressed at least 3:1, nothing further apart than MOST, no black, no white, no strong colour over a large
## area, and no page with colours of its own. Contrast as WCAG 2 counts it.
##   -s res://tests/colours_test.gd   (launcher/tools/check.py)

const Ui := preload("res://scripts/ui/ui.gd")
const Look := preload("res://scripts/ui/model_look.gd")
const Raised := preload("res://scripts/ui/raised.gd")

const READ := 4.5
const SEE := 3.0
const MOST := 12.0  # white on the old near-black was 17.7
const STEP := 1.6  # between a box and the page it is on
const SHADED := 1.6  # between the top of a box and its bottom
const DARKEST := 0.012  # relative luminance; black is 0
const LIGHTEST := 0.45  # of a button
const STRONGEST := 0.5  # saturation of a box or a button

## Files that draw something else than the launcher's own surface, or only make a thing paler.
const OTHERS := ["ui.gd", "model_look.gd", "gear.gd", "stage.gd", "ground.gd", "raised.gd"]
const PLAIN := ["Color.WHITE if texture != null else Color(1, 1, 1, 0.4)"]

var passed := 0
var failed := 0


func _initialize() -> void:
	var t := Ui.theme("")
	_texts()
	_boxes()
	_buttons(t)
	_fields(t)
	_rings(t)
	_tracks(t)
	_cards(t)
	_apart()
	_shapes()
	_sources()
	Ui.release()
	print("%d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func check(ok: bool, what: String, got: Variant = "") -> void:
	passed += int(ok)
	failed += int(not ok)
	if not ok:
		print("FAIL  %s   %s" % [what, got])


static func contrast(a: Color, b: Color) -> float:
	var x := a.srgb_to_linear().get_luminance()
	var y := b.srgb_to_linear().get_luminance()
	return (maxf(x, y) + 0.05) / (minf(x, y) + 0.05)


## `back`: a colour, or all that a shaded box goes through (its two ends).
func between(what: String, text: Color, back: Variant, least := READ) -> void:
	if back is Array:
		for b: Color in back:
			between(what, text, b, least)
		return
	var c := contrast(text, back)
	check(c >= least and c <= MOST, "%s: %.1f:1, not between %.1f and %.1f" % [what, c, least, MOST], "#%s on #%s" % [text.to_html(false), (back as Color).to_html(false)])


func soft(what: String, back: Variant) -> void:
	if back is Array:
		for b: Color in back:
			soft(what, b)
		return
	var l := (back as Color).srgb_to_linear().get_luminance()
	check(l >= DARKEST and l <= LIGHTEST, what + " is neither black nor glaring", "%.3f" % l)
	check(back.s <= STRONGEST, what + " isn't a strong colour", "%.2f" % back.s)


func _back(t: Theme, state: String, type: String) -> Array:
	var s := t.get_stylebox(state, type)
	return [(s as StyleBoxFlat).bg_color] if s is StyleBoxFlat else [s.get("from"), s.get("to")]


func _box(name: String) -> Array:
	return [Ui.BOXES[name][0], Ui.BOXES[name][1]] + ([Ui.LIT_SIDE] if name == "side" else [])


func _texts() -> void:
	var grounds := {"the page": [Ui.BACK, Ui.LIT, Ui.LIT.blend(Ui.GLOW)], "the list of pages": _box("side")}
	for name: String in Ui.BOXES:
		if not name in ["picture", "mark", "tile", "chip"]:
			grounds[name] = _box(name)
	var texts := {"text": Ui.TEXT, "a heading": Ui.CAPTION, "small print": Ui.MUTED, "good": Ui.GOOD, "a warning": Ui.WARN, "bad": Ui.BAD, "a link": Ui.LINK}
	for on: String in grounds:
		for name: String in texts:
			between("%s on %s" % [name, on], texts[name], grounds[on])
	between("code", Ui.CODE, _box("deep"))
	for on: String in ["frame", "note"]:
		between("a word of code on " + on, Ui.CODE_WORD, _box(on))
	between("what is chosen", Ui.ON_MARK, _box("mark"))


## A slider's track past its handle: without it every slider looks full.
func _tracks(t: Theme) -> void:
	var track: Color = _back(t, "slider", "HSlider")[0]
	for name: String in ["deep", "card", "frame", "dialog"]:
		for end: Color in _box(name):
			var seen := contrast(end.blend(track), end)
			check(seen >= 1.25 and seen <= SHADED, "a slider's track shows softly on " + name, "%.2f:1" % seen)


func _boxes() -> void:
	for name: String in Ui.BOXES:
		soft("the box " + name, _box(name))
		if not name in ["mark", "tile"]:
			for end: Color in _box(name):
				check(contrast(end, Ui.BACK) <= STEP, "the box %s is close to the page" % name, "%.2f:1" % contrast(end, Ui.BACK))
		check(contrast(_box(name)[0], _box(name)[1]) <= SHADED, "the box %s is shaded gently" % name, contrast(_box(name)[0], _box(name)[1]))
	between("a page's picture on its tile", Ui.ON_MARK, _box("tile"))
	between("a card's picture on its chip", Ui.ACCENT, _box("chip"))
	soft("what a model stands before", Look.BACKDROP)
	between("words before a model", Ui.MUTED, Look.BACKDROP)
	check(contrast(Look.BACKDROP, Ui.EDGE) >= 1.4, "the line round it can be seen: it is the game's colour, as dark as the page", contrast(Look.BACKDROP, Ui.EDGE))
	var over := Ui.BACK.blend(Ui.SHADE)
	for end: Color in _box("dialog"):
		check(contrast(over, end) >= 1.2, "a dialog stands out from the page behind it", contrast(over, end))


func _buttons(t: Theme) -> void:
	for type: String in ["Button", "Button_go", "Button_danger", "Button_dark", "OptionButton"]:
		for s: Array in [["normal", "font_color"], ["hover", "font_hover_color"], ["pressed", "font_pressed_color"], ["hover_pressed", "font_hover_pressed_color"]]:
			between("%s, %s" % [type, s[0]], t.get_color(s[1], type), _back(t, s[0], type))
			soft("%s, %s" % [type, s[0]], _back(t, s[0], type))
		between(type + ", disabled", t.get_color("font_disabled_color", type), _back(t, "disabled", type), SEE)
		check(contrast(t.get_color("font_color", type), t.get_color("font_disabled_color", type)) >= 1.5 or contrast(_back(t, "normal", type)[-1], _back(t, "disabled", type)[0]) >= 2.0,
			type + ": one that can't be pressed looks different")
		check(_back(t, "hover", type) != _back(t, "normal", type), type + " answers the mouse")
	for type: String in ["Nav", "NavPage"]:
		for on: String in ["frame", "deep", "side"]:
			between("%s on %s" % [type, on], t.get_color("font_color", type), _box(on))
		between(type + ", hover", t.get_color("font_hover_color", type), _back(t, "hover", type))
		between(type + ", chosen", t.get_color("font_pressed_color", type), _box("mark"))
	for state: String in ["icon_pressed_color", "icon_hover_pressed_color"]:
		between("the open page's icon", t.get_color(state, "NavPage"), _box("mark"), SEE)
	between("a page's icon", t.get_color("icon_normal_color", "NavPage"), _box("side"), SEE)


func _fields(t: Theme) -> void:
	for type: String in ["LineEdit", "TextEdit"]:
		soft(type, _back(t, "normal", type))
		check(contrast(_back(t, "normal", type)[0], Ui.BACK) <= STEP, type + " is close to the page")
		for state: String in ["normal", "focus"]:
			between("%s, %s" % [type, state], t.get_color("font_color", type), _back(t, state, type))
			between("%s, %s, what could be written there" % [type, state], t.get_color("font_placeholder_color", type), _back(t, state, type))
		between(type + " that can't be changed", t.get_color("font_readonly_color", type), _back(t, "read_only", type))
		between(type + ", selected", t.get_color("font_selected_color", type), t.get_color("selection_color", type))
	between("a menu", t.get_color("font_color", "PopupMenu"), _back(t, "panel", "PopupMenu"))
	between("a menu, hover", t.get_color("font_hover_color", "PopupMenu"), _back(t, "hover", "PopupMenu"))
	between("a tooltip", t.get_color("font_color", "TooltipLabel"), _back(t, "panel", "TooltipPanel"))
	between("a list", t.get_color("font_color", "ItemList"), _back(t, "panel", "ItemList"))
	between("a list, small print", Ui.MUTED, _back(t, "panel", "ItemList"))
	between("a list, chosen", t.get_color("font_selected_color", "ItemList"), _back(t, "selected", "ItemList"))
	between("selected words", t.get_color("font_selected_color", "RichTextLabel"), t.get_color("selection_color", "RichTextLabel"))
	# A log (ui/log_view.gd) stands on a list's ground.
	for p: Array in [["text", Ui.TEXT], ["an error", Ui.BAD], ["a warning", Ui.WARN], ["what belongs to it", Ui.MUTED], ["a line's number", Ui.FAINT], ["how many alike", Ui.ACCENT]]:
		between("a log, " + str(p[0]), p[1], _back(t, "panel", "ItemList"))
		if not str(p[0]) in ["a line's number", "how many alike"]:
			between("a log, found words in " + str(p[0]), p[1], [Ui.FOUND])
	for p: Array in [["the text", Ui.ON_MARK, READ], ["the ring round found words", Ui.ACCENT, SEE]]:
		between("a log, chosen, " + str(p[0]), p[1], [Ui.BOXES["mark"][0], Ui.FOUND], p[2])
	check(contrast(Ui.FOUND, _back(t, "panel", "ItemList")[0]) >= 1.4, "found words can be seen", contrast(Ui.FOUND, _back(t, "panel", "ItemList")[0]))
	for color: Color in [Ui.BAD, Ui.WARN]:
		between("how many errors or warnings", Ui.DARK, [color])
	for end: Color in _back(t, "fill", "ProgressBar"):
		between("how far it is", end, _back(t, "background", "ProgressBar"), SEE)
	between("a slider", _back(t, "grabber_area", "HSlider")[0], _back(t, "slider", "HSlider"), SEE)


## The cards of a list (ui/item.gd, ui/rows.gd): at rest, under the mouse, chosen and switched off are told apart, and from
## the ground they lie on. What is chosen has a bar as well, so not by its colour alone.
func _cards(t: Theme) -> void:
	var barred := ["mark", "card_selected"]
	var looks := {"at rest": "card", "under the mouse": "card_hover", "chosen": "mark", "chosen among others that stay readable": "card_selected", "switched off": "card_off"}
	for a: String in looks:
		between("the name on a card %s" % a, Ui.ON_MARK if looks[a] == "mark" else Ui.TEXT, _box(looks[a]))
		check(contrast(_box(looks[a])[0], _box("deep")[0]) >= 1.12, "a card %s lies on the list's ground" % a, "%.2f:1" % contrast(_box(looks[a])[0], _box("deep")[0]))
		check(contrast(Ui.BOXES[looks[a]][2], _box("deep")[0]) >= 1.35, "and has an edge there", "%.2f:1" % contrast(Ui.BOXES[looks[a]][2], _box("deep")[0]))
		for b: String in looks:
			if a < b and barred.has(looks[a]) == barred.has(looks[b]):  # else the bar tells them apart
				var edges := contrast(Ui.BOXES[looks[a]][2], Ui.BOXES[looks[b]][2])
				check(maxf(contrast(_box(looks[a])[0], _box(looks[b])[0]), edges) >= 1.15, "a card %s isn't like one %s" % [a, b], edges)
	for state: String in ["pressed", "hover_pressed"]:
		var bar := t.get_stylebox(state, "Item").get("bar") as StyleBoxFlat
		check(bar != null, "a chosen card has a bar")
		if bar != null:
			between("the bar of a chosen card", bar.bg_color, _box("mark"), SEE)
	check(t.get_stylebox("normal", "Item").get("bar") == null, "one that isn't has none")
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		check(t.get_stylebox(state, "Item").get_minimum_size() == t.get_stylebox("normal", "Item").get_minimum_size(), "nothing on a card moves when it is " + state)


## The ring round what has the keyboard, against all it can stand on, and the other small marks.
func _rings(t: Theme) -> void:
	for type: String in ["Button", "Button_go", "Button_danger", "Button_dark", "OptionButton", "CardButton", "Nav", "Item", "NavPage", "LineEdit", "TextEdit", "CheckBox", "CheckButton", "ItemList"]:
		var look := t.get_stylebox("focus", type)
		var ring := (look if look is StyleBoxFlat else look.get("flat")) as StyleBoxFlat
		check(ring.border_width_left >= 1, type + " has a ring")
		for on: String in ["window", "side", "frame", "deep", "card", "card_selected", "note", "stage"]:
			between("the ring of %s on %s" % [type, on], ring.border_color, _box(on), SEE)
	for on: String in ["side", "frame", "card"]:
		between("a switch that is on, and a dot, on " + on, Ui.ACCENT, _box(on), SEE)
	for type: String in ["CheckBox", "CheckButton"]:
		for state: String in ["unchecked", "unchecked_disabled"]:
			var mark := t.get_icon(state, type)
			check(mark.get_size() == ThemeDB.get_default_theme().get_icon("checked", type).get_size(), "%s, %s, is as large as one that is on" % [type, state], mark.get_size())
			var picture := mark.get_image()
			for at: Vector2i in [Vector2i(1, 8), Vector2i(mark.get_width() - 2, 8), Vector2i(mark.get_width() / 2, 1)]:
				var edge := picture.get_pixelv(at)
				check(edge.a > 0.95, "%s, %s, has an edge" % [type, state], [at, edge])
				for on: String in ["window", "side", "frame", "deep", "dialog", "card", "card_off", "card_selected"]:
					between("the edge of %s, %s, on %s" % [type, state, on], Color(edge, 1.0), _box(on), SEE)
	for type: String in ["Nav", "NavPage"]:
		check(_back(t, "disabled", type)[0].a == 0.0, type + ": one that can't be pressed has no box of its own")
		between(type + ", disabled", t.get_color("font_disabled_color", type), _box("deep"), SEE)
	between("the edge of what is chosen", Ui.BOXES["card_selected"][2], Ui.BACK, SEE)


## Good, warning and bad are told apart by more than how light they are.
func _apart() -> void:
	for p: Array in [[Ui.GOOD, Ui.WARN], [Ui.WARN, Ui.BAD], [Ui.GOOD, Ui.BAD], [Ui.LINK, Ui.GOOD]]:
		var way := absf(p[0].h - p[1].h)
		check(minf(way, 1.0 - way) >= 0.08, "#%s and #%s are different colours" % [p[0].to_html(false), p[1].to_html(false)], way)
	check(Ui.TEXT != Ui.CAPTION and contrast(Ui.TEXT, Ui.MUTED) >= 1.3, "small print is quieter than text", contrast(Ui.TEXT, Ui.MUTED))


## Godot draws nothing for a shape it can't cut into triangles, and says so in the log only.
func _shapes() -> void:
	for wide: float in [2.0, 2.5, 3.0, 7.0, 10.0, 33.3, 1600.0]:
		for high: float in [2.0, 3.0, 10.0, 36.0, 900.0]:
			var r := Rect2(5.5, 7.0, wide, high)
			for round: float in [0.0, 1.0, 4.0, 9.0]:
				var points: PackedVector2Array = Raised.outline(r, clampf(round, 0.0, minf(wide, high) * 0.5 - 0.25))
				var inside := Array(points).all(func(p: Vector2) -> bool: return r.grow(0.01).has_point(p))
				check(inside and Geometry2D.triangulate_polygon(points).size() == (points.size() - 2) * 3, "a box of %s with corners of %s can be drawn" % [r.size, round])


## The colours are ui.gd's: a page with its own wouldn't be looked at here.
func _sources() -> void:
	var own := RegEx.create_from_string("\\bColor8?\\(|\\bColor\\.[A-Z]")
	var files := ["res://scripts/main.gd"]
	for dir: String in ["res://scripts/ui", "res://scripts/pages"]:
		for f in DirAccess.get_files_at(dir):
			if f.ends_with(".gd") and not OTHERS.has(f):
				files.append(dir.path_join(f))
	check(files.size() > 20, "the pages are looked at", files.size())
	for f: String in files:
		var n := 0
		for line in FileAccess.get_file_as_string(f).split("\n"):
			n += 1
			if own.search(line) != null and not PLAIN.any(func(p: String) -> bool: return line.contains(p)):
				check(false, "%s:%d has a colour of its own" % [f, n], line.strip_edges())
	var first: Color = ProjectSettings.get_setting("application/boot_splash/bg_color")
	check(first.is_equal_approx(Ui.BACK) or first.to_html() == Ui.BACK.to_html(), "the window opens in the page's colour", first.to_html())
