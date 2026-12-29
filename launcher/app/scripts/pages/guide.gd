extends "res://scripts/ui/page.gd"
## The guide: Zenith's pages and documents (core/docs.gd) with a search on the left, the open one on the right, and what
## is in it beside that, or behind a button where there is no room. In a small window the list and the page take turns.

const GuidePage := preload("res://scripts/ui/guide_page.gd")
const Markdown := preload("res://scripts/ui/markdown.gd")
const Text := preload("res://scripts/ui/markdown_text.gd")

const SEARCH_WAIT := 0.25
const FROM := {"install": "It came with the Zenith version you have.",
	"kept": "Downloaded from GitHub earlier.", "web": "Downloaded from GitHub just now."}
const FIRST := "start"
## px: the list and the page beside each other; the contents beside both; how wide a text is at most, to read it well
const TWO := 860.0
const THREE := 1250.0
const PAGE_WIDTH := 800.0  # its tables and pictures
const TEXT_WIDTH := 690.0  # its lines
const LIST_WIDTH := 276.0
const CONTENTS_WIDTH := 236.0
const HEADING_READ := 90.0  # px under the top: a heading up there is the one being read

var _search: LineEdit
var _left_side: Control
var _left: VBoxContainer
var _left_scroll: ScrollContainer
var _right_side: Control
var _contents: VBoxContainer  # beside the page
var _contents_side: Control
var _contents_button: MenuButton
var _aim := ""  # the heading one went to last: near the page's end it can't be at the top
var _all: Button  # a small window's way to the list
var _where: Label
var _from: Label
var _back: Button
var _ahead: Button
var _web: Button
var _reader: ScrollContainer
var _text: VBoxContainer
var _room: MarginContainer  # around the text
var _open_id := ""
var _view: Control
var _headings: Array = []  # [words, anchor] of the open one
var _trail: Array = []  # [id, scroll] of those before this one
var _coming: Array = []  # the same, of those Back came from
var _unfolded := {}  # group -> whether it is open, once the player pressed it
var _listing := false  # a small window shows the list
var _turn := 0  # the newest search, or document asked for
var _asked := 0
var _marking := false
var _of := ""  # the version the open document is for
var _marks := PackedStringArray()  # the words marked on the open page


func build() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_search = LineEdit.new()
	_search.placeholder_text = "Search the guide"
	_search.accessibility_name = "Search the guide"
	_search.clear_button_enabled = true
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.text_changed.connect(func(_t: String) -> void: _look_soon())
	_search.text_submitted.connect(func(_t: String) -> void: _fill_left())
	var made := Ui.scroll_list(2)
	_left_scroll = made[0]
	_left_scroll.follow_focus = true
	_left = made[1]
	_left_side = Ui.panel("deep", Ui.column([_search, _left_scroll], 10))
	_left_side.custom_minimum_size.x = LIST_WIDTH
	var doc := Markdown.reader()
	_reader = doc[0]
	_text = doc[1]
	_room = _text.get_parent()
	_all = Ui.button("All pages", _show_list.bind(true), "dark", "The list of pages, and the search")
	_back = Ui.button("Back", _go_back, "dark", "To the page before this one (Alt+Left)")
	_ahead = Ui.button("Forward", _go_ahead, "dark", "To the page you came back from (Alt+Right)")
	_where = Ui.label("", Ui.SMALL, Ui.MUTED)
	_where.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_where.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_from = Ui.label("", Ui.SMALL, Ui.MUTED)
	_contents_button = MenuButton.new()
	_contents_button.text = "On this page"
	_contents_button.flat = false
	_contents_button.theme_type_variation = "Button_dark"
	_contents_button.get_popup().index_pressed.connect(func(n: int) -> void: _to_heading(str(_headings[n][1])))
	_web = Ui.button("Open on GitHub", _open_web, "dark")
	var bar := Ui.row([_all, _back, _ahead, _where, _contents_button, _web])
	var beside := Ui.scroll_list(0)
	_contents = beside[1]
	_contents_side = beside[0]
	var reading := Control.new()  # the contents stand in the room beside the text, so the scroll bar is at the edge
	reading.size_flags_vertical = Control.SIZE_EXPAND_FILL
	reading.add_child(_reader)
	reading.add_child(_contents_side)
	_reader.set_anchors_preset(Control.PRESET_FULL_RECT)
	_right_side = Ui.panel("frame", Ui.column([bar, _from, reading], 8))
	_right_side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var split := Ui.row([_left_side, _right_side], 12)
	split.set_anchors_preset(Control.PRESET_FULL_RECT)
	var all := Control.new()  # it has no smallest size, so the page can get too small for both, and _fit() sees that
	all.size_flags_vertical = Control.SIZE_EXPAND_FILL
	all.add_child(split)
	add_child(all)
	resized.connect(_fit)
	_reader.resized.connect(_fit_text)
	_reader.get_v_scroll_bar().value_changed.connect(func(_v: float) -> void: _mark_soon())
	subtitle = "How to play, how to change it, and what to do when something is wrong"


## args: {"id": a page or document, "anchor": a heading in it, "search": words}
func shown(args: Dictionary = {}) -> void:
	if app.docs == null:
		return
	if args.has("search"):
		_search.text = str(args["search"])
		_listing = true
	if args.has("id"):
		_go(str(args["id"]), str(args.get("anchor", "")))
	elif _open_id == "":
		_go(_last())
	elif _of != _version_now():
		_load(_open_id, "", _reader.scroll_vertical, false)
	_fill_left()
	_fit()


func first_focus() -> Control:
	return _reader if _right_side.visible else _search


## The page one was on when the launcher was closed.
func _last() -> String:
	var kept: Variant = app.config.get_value("guide", "last") if app.config != null else null
	var ids: Array = (app.docs.call("list") as Array).map(func(d: Dictionary) -> String: return str(d["id"]))
	return str(kept) if ids.has(kept) else FIRST if ids.has(FIRST) else str(ids[0])


func _version_now() -> String:
	return str((app.installs.call("current") as Dictionary).get("dir", "")) if app.installs != null else ""


func _open_web() -> void:
	var url := str(app.docs.call("url", _open_id))
	if Text.web(url):
		OS.shell_open(url)


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if not is_visible_in_tree() or not key.pressed or app.has_method("dialog_open") and app.dialog_open():
		return
	if key.is_command_or_control_pressed() and key.keycode == KEY_F:
		_show_list(true)
		_search.grab_focus()
		_search.select_all()
	elif key.alt_pressed and key.keycode == KEY_LEFT:
		_go_back()
	elif key.alt_pressed and key.keycode == KEY_RIGHT:
		_go_ahead()
	else:
		return
	accept_event()


## The two buttons at a mouse's side.
func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_XBUTTON1, MOUSE_BUTTON_XBUTTON2] and is_visible_in_tree():
		if event.button_index == MOUSE_BUTTON_XBUTTON1:
			_go_back()
		else:
			_go_ahead()
		get_viewport().set_input_as_handled()


# --- room ----------------------------------------------------------------------------------------------------------

func _fit() -> void:
	var two := size.x >= TWO
	_left_side.visible = two or _listing
	_left_side.size_flags_horizontal = Control.SIZE_FILL if two else Control.SIZE_EXPAND_FILL
	_right_side.visible = two or not _listing
	_all.visible = not two
	_contents_side.visible = size.x >= THREE and _headings.size() > 1
	_contents_button.visible = size.x < THREE and _headings.size() > 1


## A line of more than about 90 letters is hard to follow, so in a wide window there is room beside the text.
func _fit_text() -> void:
	_room.add_theme_constant_override("margin_right", maxi(Ui.GAP, int(_reader.size.x - PAGE_WIDTH - 14.0)))
	_contents_side.position = Vector2(PAGE_WIDTH + 36.0, 4)
	_contents_side.size = Vector2(minf(CONTENTS_WIDTH, _reader.size.x - PAGE_WIDTH - 60.0), _reader.size.y - 8.0)


func _show_list(on: bool) -> void:
	_listing = on
	_fit()
	if on and size.x < TWO:
		_search.grab_focus()


# --- the left side -------------------------------------------------------------------------------------------------

func _look_soon() -> void:
	_turn += 1
	var mine := _turn
	await get_tree().create_timer(SEARCH_WAIT).timeout
	if mine == _turn:
		_fill_left()


func _fill_left() -> void:
	_turn += 1
	Ui.clear(_left)
	if _search.text.strip_edges() != "":
		_fill_found()
		return
	var group := ButtonGroup.new()
	var under := ""
	var open := true
	for d: Dictionary in app.docs.call("list"):
		if str(d["group"]) != under:
			under = str(d["group"])
			open = bool(_unfolded.get(under, not bool(d["folded"]) or _group_of(_open_id) == under))
			_left.add_child(_group_head(under, open))
		if not open:
			continue
		var b := Ui.button(str(d["title"]), _go.bind(str(d["id"])), "normal", str(d["about"]))
		_as_row(b)
		b.button_group = group
		b.set_pressed_no_signal(str(d["id"]) == _open_id)
		b.set_meta("id", str(d["id"]))
		_left.add_child(b)


func _group_of(id: String) -> String:
	for d: Dictionary in app.docs.call("list"):
		if str(d["id"]) == id:
			return str(d["group"])
	return ""


func _group_head(name_of: String, open: bool) -> Button:
	var b := Ui.button(("▾  " if open else "▸  ") + name_of, func() -> void:
		_unfolded[name_of] = not open
		_fill_left())
	_as_row(b, 6)
	b.toggle_mode = false
	b.ready.connect(func() -> void: b.add_theme_font_override("font", Ui.bold()))
	b.add_theme_font_size_override("font_size", Ui.SMALL)
	b.add_theme_color_override("font_color", Ui.CAPTION)
	return b


## A line of a list: a page's name, or a heading of the open one.
static func _as_row(b: Button, pad := 22) -> void:
	b.theme_type_variation = "Nav"
	b.toggle_mode = true
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.add_theme_font_size_override("font_size", Ui.BODY)
	b.ready.connect(func() -> void:
		b.add_theme_font_override("font", b.get_theme_default_font())  # so many names in bold would be a wall
		for state: String in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
			var look := b.get_theme_stylebox(state).duplicate() as StyleBox
			look.content_margin_left = pad
			look.content_margin_right = 8.0
			look.content_margin_top = 4.0
			look.content_margin_bottom = 4.0
			b.add_theme_stylebox_override(state, look))


## Where one is on the page: a bar and a colour, quieter than what is chosen in the list of pages.
static func _as_mark(b: Button) -> void:
	b.add_theme_font_size_override("font_size", 14)
	b.add_theme_color_override("font_color", Ui.MUTED)
	b.add_theme_color_override("font_pressed_color", Ui.ACCENT)
	b.add_theme_color_override("font_hover_pressed_color", Ui.ACCENT)
	b.ready.connect(func() -> void:
		for state: String in ["normal", "pressed", "hover_pressed"]:
			var look := StyleBoxFlat.new()
			look.draw_center = false
			look.border_width_left = 1 if state == "normal" else 3
			look.border_color = Ui.EDGE if state == "normal" else Ui.ACCENT
			for side: int in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
				look.set_content_margin(side, [12.0, 4.0, 8.0, 4.0][side])
			b.add_theme_stylebox_override(state, look))


func _fill_found() -> void:
	var found: Array = app.docs.call("search", _search.text)
	var all := (app.docs.call("list") as Array).size()
	var here := int(app.docs.call("searchable"))
	if found.is_empty():
		_left.add_child(Ui.label("Nothing found. Try fewer or shorter words.", Ui.BODY, Ui.MUTED, true))
	var under := ""
	for f: Dictionary in found:
		if str(f["title"]) != under:
			under = str(f["title"])
			_left.add_child(Ui.label(under, Ui.SMALL, Ui.CAPTION))
		_left.add_child(_result(f))
	if here < all:
		_left.add_child(Ui.label("%d longer documents aren't on this computer yet, so they weren't searched. Open one once to have it searched too." % (all - here), Ui.SMALL, Ui.MUTED, true))


## One part that was found: its heading and some of its words, those searched for marked.
func _result(f: Dictionary) -> Control:
	var heading := str(f["heading"]) if str(f["heading"]) != "" else str(f["title"])
	var words := RichTextLabel.new()
	words.fit_content = true
	words.scroll_active = false
	words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	words.size = Vector2(LIST_WIDTH - 60.0, 0)
	words.add_theme_font_size_override("normal_font_size", Ui.SMALL)
	words.add_theme_color_override("default_color", Ui.MUTED)
	words.add_theme_constant_override("text_highlight_v_padding", 0)
	words.add_theme_constant_override("text_highlight_h_padding", 1)
	for part: Array in Text.marked(str(f["excerpt"]), _find()):
		if bool(part[1]):
			words.push_bgcolor(Ui.FOUND)
			words.push_color(Ui.TEXT)
		words.add_text(str(part[0]))
		if bool(part[1]):
			words.pop()
			words.pop()
	var card := Ui.card_button(Ui.column([Ui.title(heading), words], 2), _go.bind(str(f["id"]), str(f["anchor"]), true), "%s: %s, %s" % [f["title"], heading, f["excerpt"]])
	(card.get_child(0).get_child(0) as Label).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return card


func _find() -> PackedStringArray:
	return app.docs.call("important", _search.text)


# --- the page ------------------------------------------------------------------------------------------------------

## `searched`: from what the search found, so its words are marked on the page.
func _go(id: String, anchor := "", searched := false) -> void:
	_listing = false
	var marks := _find() if searched else PackedStringArray()
	if id == _open_id and _of == _version_now() and marks == _marks:
		if anchor != "" and _view != null:
			_to_heading(anchor)
		elif anchor == "":
			_reader.scroll_vertical = 0
		_fit()
		return
	if _open_id != "" and _open_id != id:
		_trail.append([_open_id, _reader.scroll_vertical])
		_coming.clear()
	_marks = marks
	_load(id, anchor, 0, false)


func _go_back() -> void:
	_step(_trail, _coming)


func _go_ahead() -> void:
	_step(_coming, _trail)


func _step(from: Array, to: Array) -> void:
	if from.is_empty():
		return
	to.append([_open_id, _reader.scroll_vertical])
	var next: Array = from.pop_back()
	_marks = PackedStringArray()
	_load(str(next[0]), "", int(next[1]), false)


func _load(id: String, anchor: String, scroll: int, manual: bool) -> void:
	_asked += 1
	var mine := _asked
	var group_before := _group_of(_open_id)
	_open_id = id
	_aim = anchor
	_of = _version_now()
	_back.disabled = _trail.is_empty()
	_ahead.disabled = _coming.is_empty()
	_web.visible = str(app.docs.call("url", id)) != ""
	for d: Dictionary in app.docs.call("list"):
		if str(d["id"]) == id:
			_where.text = "%s  ›  %s" % [d["group"], d["title"]]
	if _search.text.strip_edges() == "" and _group_of(id) != group_before:
		_fill_left()
	for c in _left.get_children():
		if c is Button and c.has_meta("id"):
			(c as Button).set_pressed_no_signal(str(c.get_meta("id")) == id)
	Ui.clear(_text)
	_view = null
	_show_from("")
	_show_headings([])
	var how := {"open_doc": func(path: String, at: String) -> void: _go(str(app.docs.call("resolve", id, path + ("#" + at if at != "" else ""))), at),
		"has_doc": func(path: String) -> bool: return str(app.docs.call("resolve", id, path)) != "",
		"name_of": func(path: String) -> String: return _title_of(str(app.docs.call("resolve", id, path))),
		"open_app": _open_app, "widest": TEXT_WIDTH, "find": _marks, "base_url": str(app.docs.call("base_url", id))}
	var page: Dictionary = app.docs.call("page", id)
	if not page.is_empty():
		_view = GuidePage.render(page, how)
		_show_headings(GuidePage.contents(page))
	else:
		var done := busy("Opening the document")
		var got: Dictionary = await app.docs.call("text", id, manual)
		done.call()
		if mine != _asked:
			return  # another one was opened meanwhile
		if not bool(got["ok"]):
			_missing(id, anchor, str(got["error"]), manual)
			return
		_show_from(str(FROM.get(str(got["source"]), "")))
		_view = Markdown.render(str(got["text"]), how)
		_show_headings((_view.get("blocks") as Array).filter(func(b: Dictionary) -> bool: return str(b["t"]) == "h" and int(b["level"]) == 2).map(
			func(b: Dictionary) -> Array: return [Text.plain(b["text"]), str(b["anchor"])]))
	if app.config != null and manual == false and app.config.get_value("guide", "last") != id:
		app.config.set_value("guide", "last", id)
	_text.add_child(_view)
	_mark_when_built(_view)
	_reader.scroll_vertical = 0
	if anchor != "":
		_view.call("scroll_to", anchor)
		if not _marks.is_empty():
			_to_mark(_view, anchor)
	elif scroll > 0:
		if not bool(_view.get("done")):
			await Signal(_view, "built")
		for n in 3:
			await get_tree().process_frame
		if mine == _asked:
			_reader.scroll_vertical = scroll


## Under a long heading the word that was searched for can be out of sight: then on to it.
func _to_mark(view: Control, anchor: String) -> void:
	for n in 30:  # a folded part is made only now
		await get_tree().process_frame
	if view != _view or not is_instance_valid(view) or not (view.get("anchors") as Dictionary).has(anchor):
		return
	var from: float = (view.get("anchors")[anchor] as Control).global_position.y
	for l: Control in view.get("found"):
		if l.is_visible_in_tree() and l.global_position.y >= from - 1.0:
			if l.global_position.y > _reader.global_position.y + _reader.size.y - 80.0:
				_reader.scroll_vertical += int(l.global_position.y - _reader.global_position.y - _reader.size.y * 0.35)
			return


func _title_of(id: String) -> String:
	for d: Dictionary in app.docs.call("list"):
		if str(d["id"]) == id:
			return "\"%s\"" % d["title"]
	return "it"


## "settings/Video/graphics/vsync", or a page of the launcher alone.
func _open_app(where: String) -> void:
	var parts := where.split("/")
	app.open_page(parts[0], {"group": parts[1], "key": parts[2] + "/" + parts[3]} if parts.size() == 4 else {})


func _show_from(words: String) -> void:
	_from.text = words
	_from.visible = words != ""


func _missing(id: String, anchor: String, error: String, manual: bool) -> void:
	if not bool(app.net.call("allowed", true)):
		_text.add_child(Ui.empty("This document isn't on this computer, and the launcher is offline.\nStart it without --offline to download it, or open it on GitHub.", "guide"))
		return
	var text := "This document isn't on this computer yet."
	if manual or error != "offline":
		text = "This document couldn't be downloaded: %s.\nTry again, or open it on GitHub." % error
	_text.add_child(Ui.empty(text))
	var b := Ui.button("Download it from GitHub", _load.bind(id, anchor, 0, true), "go")
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_text.add_child(b)


# --- what is on the page -------------------------------------------------------------------------------------------

func _show_headings(list: Array) -> void:
	_headings = list
	Ui.clear(_contents)
	_contents_button.get_popup().clear()
	if list.size() > 1:
		_contents.add_child(Ui.label("On this page", Ui.SMALL, Ui.CAPTION))
	var group := ButtonGroup.new()
	for h: Array in list:
		_contents_button.get_popup().add_item(str(h[0]))
		var b := Ui.button(str(h[0]), _to_heading.bind(str(h[1])))
		_as_row(b, 12)
		_as_mark(b)
		b.button_group = group
		b.set_meta("anchor", str(h[1]))
		_contents.add_child(b)
	_fit()


func _to_heading(anchor: String) -> void:
	_aim = anchor
	if _view != null:
		_view.call("scroll_to", anchor)


func _mark_when_built(view: Control) -> void:
	if not bool(view.get("done")):
		await Signal(view, "built")
	for n in 3:  # until everything has its place
		await get_tree().process_frame
	if view == _view:
		_mark_heading()


## The page is where it was scrolled to only at the end of the frame.
func _mark_soon() -> void:
	if _marking or not _contents_side.visible:
		return
	_marking = true
	await get_tree().process_frame
	await get_tree().process_frame
	_marking = false
	_mark_heading()


## In the list beside the page: the heading one is reading under.
func _mark_heading() -> void:
	if not _contents_side.visible or _view == null:
		return
	var there: Dictionary = _view.get("anchors")
	var top := _reader.global_position.y
	var line := top + HEADING_READ
	var bar := _reader.get_v_scroll_bar()
	if there.has(_aim) and bar.value >= bar.max_value - bar.page - 2.0 and (there[_aim] as Control).global_position.y < top + _reader.size.y:
		line = maxf(line, (there[_aim] as Control).global_position.y + 1.0)
	var now: Button = null
	for b in _contents.get_children():
		if b is Button and there.has(str(b.get_meta("anchor"))):
			var h: Control = there[str(b.get_meta("anchor"))]
			if now == null or h.global_position.y <= line:
				now = b
	if now != null and not now.button_pressed:
		now.button_pressed = true
