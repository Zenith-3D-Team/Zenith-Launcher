extends RefCounted
## GitHub-flavoured markdown as controls: what Zenith's release notes and documents use, no more. The text goes in with
## RichTextLabel's add_text(), never as BBCode, so nothing written in a document can turn into markup of ours, and only
## http(s) links are ever opened.
##
## render(md, opts) returns at once; the document is built a few milliseconds a frame (RUNNING.md is 190 KB).
## opts: open_doc: Callable(path, anchor)  a relative link to another document ("ADDONS.md", "the-folder")
##       has_doc: Callable(path) -> bool   whether open_doc has that one; the others open as base_url says
##       base_url: String                  other relative links open there (the document's folder on GitHub)
##       open_app: Callable(where)         a page of the launcher ("settings/Video/graphics/vsync"), from Zenith's pages
##       widest: float                     px a line of text is at most; tables and pictures take all there is
##       find: PackedStringArray           words (in small letters) to mark: what was searched for
##       open_url: Callable(url)           instead of the browser (tests)

const Ui := preload("res://scripts/ui/ui.gd")
const Text := preload("res://scripts/ui/markdown_text.gd")
const TextTable := preload("res://scripts/ui/text_table.gd")
const Keycap := preload("res://scripts/ui/keycap.gd")

const HEAD_SIZES := [26, 21, 18, 16, 15, 15]
const FRAME_MSEC := 6
const FRAME_CHARS := 6000  # text laid out a frame: the layout comes after the building and isn't in FRAME_MSEC
const INDENT := 22
const NARROWEST := 160.0


static func render(md: String, opts := {}) -> Control:
	var v := View.new()
	v.opts = opts
	v.blocks = Text.parse(md)
	return v


# --- the controls --------------------------------------------------------------------------------------------------

## A ScrollContainer to put a rendered document in: [it, the box to fill]. The arrow, page, Home and End keys scroll it.
static func reader() -> Array:
	var made := Ui.scroll_list()
	var s: ScrollContainer = made[0]
	# A figure is higher where it is wider. With a bar that comes and goes, a page just as high as its window would be without it,
	# then with it, and so on in one frame until Godot has no memory for it left and ends.
	s.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	s.focus_mode = Control.FOCUS_ALL
	s.gui_input.connect(func(event: InputEvent) -> void:
		var step := 0.0
		if event.is_action_pressed("ui_down", true):
			step = 60.0
		elif event.is_action_pressed("ui_up", true):
			step = -60.0
		elif event.is_action_pressed("ui_page_down", true):
			step = s.size.y * 0.9
		elif event.is_action_pressed("ui_page_up", true):
			step = -s.size.y * 0.9
		elif event.is_action_pressed("ui_home"):
			step = -1.0e7
		elif event.is_action_pressed("ui_end"):
			step = 1.0e7
		if step != 0.0:
			s.scroll_vertical = int(clampf(s.scroll_vertical + step, 0.0, 1.0e7))
			s.accept_event())
	return made


## Gives what is in it all the room there is, but no more than so many px. (Control's custom_maximum_size would make a
## text at least that wide as well.)
class Narrow extends Container:
	var most := 0.0

	func _init(of: Control, px: float) -> void:
		most = px
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_child(of)

	func _get_minimum_size() -> Vector2:
		return (get_child(0) as Control).get_combined_minimum_size()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_SORT_CHILDREN:
			fit_child_in_rect(get_child(0) as Control, Rect2(0, 0, minf(most, size.x), size.y))


## Words that can be selected and copied. In code no line ends inside "--name" or "/name": a mark no one sees stands there,
## and is left out of what is copied.
class Words extends RichTextLabel:
	const JOIN := "\u2060"
	const CPP := "C\u2060+\u2060+"
	static var _begins: RegEx = null

	static func whole(code: String) -> String:
		if _begins == null:
			_begins = RegEx.create_from_string("(?<![^\\s(=|,])(--?(?!-)|/)(?=\\S|$)")
		return _begins.sub(code, "$1" + JOIN, true)

	func _gui_input(event: InputEvent) -> void:
		var click := event as InputEventMouseButton
		if event.is_action_pressed("ui_copy"):
			_copied.call_deferred(false)
		elif click != null and click.pressed and click.button_index == MOUSE_BUTTON_RIGHT and not get_menu().id_pressed.is_connected(_chosen):
			get_menu().id_pressed.connect(_chosen)
		elif click != null and not click.pressed and click.button_index == MOUSE_BUTTON_LEFT and DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD_PRIMARY):
			_copied.call_deferred(true)

	func _chosen(id: int) -> void:
		if id == RichTextLabel.MENU_COPY:
			_copied.call_deferred(false)

	func _copied(primary: bool) -> void:
		var words := get_selected_text()
		if words.contains(JOIN):
			if primary:
				DisplayServer.clipboard_set_primary(words.replace(JOIN, ""))
			else:
				DisplayServer.clipboard_set(words.replace(JOIN, ""))


## One rendered document.
class View extends VBoxContainer:
	signal built

	var opts := {}
	var blocks: Array = []
	var done := false
	var anchors := {}  # name -> its control
	var found: Array[Control] = []  # the texts with a marked word
	var _next := 0
	var _row := 0  # of the table being built
	var _table: TextTable
	var _list: VBoxContainer = null  # the one being built: its lines are closer together than paragraphs
	var _wanted := ""
	var _nested := false
	# An inner class finds the constants of its script by name, but not the functions: this one is here.
	static var _slanted: Font = null
	static var _codes := {}  # points -> code()

	static func slanted() -> Font:
		if _slanted == null:
			var f := FontVariation.new()
			f.base_font = Ui._regular if Ui._regular != null else ThemeDB.fallback_font
			f.variation_transform = Transform2D(Vector2(1, 0.2), Vector2(0, 1), Vector2.ZERO)
			_slanted = f
		return _slanted

	## Ui.mono() as high as the text around it, so that a line with code stands as the others do, in a table's row too.
	static func code(points: int, beside: int) -> Font:
		var key := Vector2i(points, beside)
		if not _codes.has(key):
			var text: Font = Ui._regular if Ui._regular != null else ThemeDB.fallback_font
			var f := FontVariation.new()
			f.base_font = Ui.mono()
			f.set_spacing(TextServer.SPACING_TOP, maxi(0, roundi(text.get_ascent(beside) - Ui.mono().get_ascent(points))))
			f.set_spacing(TextServer.SPACING_BOTTOM, maxi(0, roundi(text.get_descent(beside) - Ui.mono().get_descent(points))))
			_codes[key] = f
		return _codes[key]

	func _init() -> void:
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		add_theme_constant_override("separation", 10)

	func _ready() -> void:
		if not done:
			_some(FRAME_MSEC, FRAME_CHARS)

	func _process(_delta: float) -> void:
		if not done:
			# Waiting to scroll to a heading further on: get there sooner, still short of a visible stall.
			_some(FRAME_MSEC if _wanted == "" else 20, FRAME_CHARS if _wanted == "" else FRAME_CHARS * 4)
		else:
			set_process(false)
			if _wanted != "":
				_scroll(_wanted)

	## Everything now (tests, and short texts).
	func finish() -> void:
		while not done:
			_some(1000, 1 << 30)

	## To the heading with this name, once it is there. False when the document has none.
	func scroll_to(anchor: String) -> bool:
		anchor = anchor.trim_prefix("#").to_lower()
		if not blocks.any(func(b: Dictionary) -> bool: return str(b.get("anchor", "")) == anchor):
			return false
		_wanted = anchor
		if done:
			_scroll(anchor)
		return true

	func _scroll(anchor: String) -> void:
		_wanted = ""
		# The containers place new text at the end of a frame, and labels get their height one later.
		for n in 3:
			if not is_inside_tree():
				return
			await get_tree().process_frame
		var to: Control = anchors.get(anchor)
		var s := get_parent()
		while s != null and not s is ScrollContainer:
			s = s.get_parent()
		if s != null and to != null:
			var sc: ScrollContainer = s
			sc.scroll_vertical = int(to.global_position.y - sc.global_position.y) + sc.scroll_vertical

	func _some(msec: int, chars: int) -> void:
		var until := Time.get_ticks_msec() + msec
		while _next < blocks.size() and Time.get_ticks_msec() <= until and chars > 0:
			var b: Dictionary = blocks[_next]
			if str(b["t"]) == "table":
				_list = null
				chars -= _table_row(b)
				if _row < (b["rows"] as Array).size():
					continue
				_row = 0
			else:
				chars -= _block(b)
			_next += 1
		if _next >= blocks.size() and not done:
			done = true
			built.emit()

	## Adds one block; returns about how much text it was.
	func _block(b: Dictionary) -> int:
		var text: Variant = b.get("text", "")
		if str(b["t"]) != "li":
			_list = null
		match str(b["t"]):
			"h":
				var level := int(b["level"])
				var h := _text(text, HEAD_SIZES[level - 1], Ui.CAPTION, true)
				if get_child_count() > 0:
					var space := MarginContainer.new()
					space.add_theme_constant_override("margin_top", 14 if level <= 2 else 6)
					space.add_child(h)
					add_child(space)
				else:
					add_child(h)
				anchors[str(b["anchor"])] = h
			"p":
				var l := _text(text)
				if text is String and l.get_parsed_text().strip_edges() == "":
					l.free()  # only tags were in it
				else:
					add_child(_indented(_narrow(l), int(b.get("indent", 0))))
			"li":
				var mark := Ui.label(str(b["bullet"]), Ui.BODY, Ui.CAPTION)
				mark.custom_minimum_size.x = INDENT
				mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
				mark.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
				if _list == null:
					_list = Ui.column([], 5)
					add_child(_list)
				_list.add_child(_indented(Ui.row([mark, _narrow(_text(text))], 8), int(b.get("indent", 0))))
			"code":
				var l := _label()
				l.custom_minimum_size.x = NARROWEST
				l.push_font(Ui.mono(), Ui.SMALL)
				l.push_color(Ui.CODE)
				l.add_text(Words.whole(str(text)))
				add_child(_indented(Ui.panel("deep", l), int(b["indent"])))
			"quote":
				var v := View.new()
				v._nested = true
				v.opts = opts
				v.blocks = b["blocks"]
				v.anchors = anchors
				v.found = found
				v.finish()
				add_child(Ui.panel("note", v))
				return 400
			"note":
				add_child(Ui.label(str(text), Ui.BODY, Ui.MUTED, true))
			"hr":
				add_child(HSeparator.new())
		return _long(text) + 40

	## A long line is hard to follow back to the start of the next one.
	func _narrow(l: Control) -> Control:
		return Narrow.new(l, float(opts["widest"])) if opts.has("widest") else l

	func _long(text: Variant) -> int:
		return str(text).length() if text is String else Text.plain(text).length()

	func _table_row(b: Dictionary) -> int:
		var rows: Array = b["rows"]
		var align: Array = b.get("align", [])
		if _row == 0:
			_table = TextTable.new()
			_table.head = bool(b.get("head", not align.is_empty()))
			_table.start(rows[0].size(), rows.map(func(r: Variant) -> Array:
				return Array(r).map(func(c: Variant) -> String: return Text.plain(c) if rows.size() < 60 else str(c))))
			for r: Variant in rows:
				for c in mini(r.size(), rows[0].size()):
					if rows.size() < 60 or r[c] is Array:
						for part: Array in Text.runs(r[c]):
							if str(part[1]).contains("c"):
								_table.also(c, str(part[0]), Ui.mono(), Ui.BODY - 1)
			add_child(_indented(_table, int(b.get("indent", 0))))
		var cells: Array[RichTextLabel] = []
		var amount := 0
		var name_of := _row == 0 and _table.head
		for c in rows[0].size():
			var text: Variant = rows[_row][c]
			cells.append(_text(text, Ui.BODY, Ui.CAPTION if name_of else Ui.TEXT, name_of, int(align[c]) if not align.is_empty() else 0))
			amount += _long(text) + 40
		_table.add_row(cells)
		_row += 1
		return amount

	func _indented(c: Control, depth: int) -> Control:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if depth <= 0:
			return c
		var m := MarginContainer.new()
		m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		m.add_theme_constant_override("margin_left", (INDENT + 8) * mini(depth, 6))
		m.add_child(c)
		return m

	func _label() -> RichTextLabel:
		var l := Words.new()
		l.bbcode_enabled = false
		l.fit_content = true
		l.scroll_active = false
		l.selection_enabled = true
		l.context_menu_enabled = true
		l.focus_mode = Control.FOCUS_CLICK
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.mouse_filter = Control.MOUSE_FILTER_PASS  # the wheel scrolls the page
		return l

	func _text(md: Variant, points := Ui.BODY, color := Ui.TEXT, thick := false, align := 0) -> RichTextLabel:
		var l := _label()
		l.add_theme_font_size_override("normal_font_size", points)
		l.add_theme_font_size_override("bold_font_size", points)
		l.add_theme_font_size_override("italics_font_size", points)
		l.add_theme_font_size_override("bold_italics_font_size", points)
		l.add_theme_color_override("default_color", color)
		l.meta_clicked.connect(_follow)
		if align != 0:
			l.push_paragraph([HORIZONTAL_ALIGNMENT_LEFT, HORIZONTAL_ALIGNMENT_CENTER, HORIZONTAL_ALIGNMENT_RIGHT][align])
		var key_before := false
		for r: Array in Text.runs(md):
			var style := str(r[1])
			if key_before and str(r[0]).begins_with("+"):  # Ctrl+F stays on one line
				r[0] = Words.JOIN + "+" + Words.JOIN + str(r[0]).substr(1)
			key_before = style == "k"
			if style in ["k", "n"]:
				var cap := Keycap.key(str(r[0]), points) if style == "k" else Keycap.mark("From " + str(r[0]), points)
				l.add_image(cap)
				continue
			var kind := Text.link_kind(str(r[2]), opts)
			var pushed := 0
			if kind != "":
				l.push_color(Ui.LINK)
				l.push_meta(str(r[2]), RichTextLabel.META_UNDERLINE_ON_HOVER, _tip(str(r[2]), kind))
				pushed += 2
			if style.contains("c"):
				l.push_font(code(maxi(points - 1, Ui.SMALL), points), maxi(points - 1, Ui.SMALL))
				pushed += 1
				if kind == "":
					l.push_color(Ui.CODE_WORD)
					pushed += 1
			elif thick or style.contains("b"):
				l.push_bold()
				pushed += 1
			elif style.contains("i"):
				l.push_font(slanted())
				pushed += 1
			if style.contains("s"):
				l.push_strikethrough()
				pushed += 1
			_words(l, str(r[0]), style.contains("c"))
			for n in pushed:
				l.pop()
		# A new control is one pixel wide until its container places it, and a long text that is laid out like that, a
		# letter a line, takes seconds. So it starts about as wide as it will be, and never gets that narrow.
		l.size = Vector2(maxf(size.x, 400.0), 0)
		l.custom_minimum_size.x = NARROWEST
		return l

	func _words(l: RichTextLabel, text: String, is_code: bool) -> void:
		var find: PackedStringArray = opts.get("find", PackedStringArray())
		if find.is_empty():
			l.add_text(Words.whole(text) if is_code else text.replace("C++", Words.CPP))
			return
		l.add_theme_constant_override("text_highlight_v_padding", 0)
		l.add_theme_constant_override("text_highlight_h_padding", 1)
		for part: Array in Text.marked(text, find):
			part[0] = Words.whole(str(part[0])) if is_code else str(part[0]).replace("C++", Words.CPP)
			if bool(part[1]):
				l.push_bgcolor(Ui.FOUND)
				l.add_text(str(part[0]))
				l.pop()
				if not found.has(l):
					found.append(l)
			else:
				l.add_text(str(part[0]))

	func _tip(to: String, kind: String) -> String:
		match kind:
			"web":
				return to
			"page":
				return str(opts["base_url"]) + to
			"doc":
				return "Opens %s here" % (str(opts["name_of"].call(to)) if opts.has("name_of") else to.get_slice("#", 0).get_file())
			"app":
				return "Opens the launcher's page for it"
		return "Goes to that part of this page"

	func _follow(meta: Variant) -> void:
		var to := str(meta)
		match Text.link_kind(to, opts):
			"web":
				_browse(to)
			"page":
				_browse(str(opts["base_url"]) + to)
			"app":
				(opts["open_app"] as Callable).call(to.trim_prefix("app:"))
			"doc":
				(opts["open_doc"] as Callable).call(to.get_slice("#", 0), to.get_slice("#", 1) if to.contains("#") else "")
			"anchor":
				# A quote's links go to the headings of the whole document.
				var v: View = self
				var up := get_parent()
				while v._nested and up != null:
					if up is View:
						v = up
					up = up.get_parent()
				v.scroll_to(to)

	func _browse(url: String) -> void:
		if opts.has("open_url"):
			(opts["open_url"] as Callable).call(url)
		elif Text.web(url):
			OS.shell_open(url)
