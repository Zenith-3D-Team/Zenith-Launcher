extends "res://scripts/ui/markdown.gd".View
## One of Zenith's pages (data/guide/, made by tools/guide_pages.py from docs/systems) as controls. It has all that a
## markdown document has, and what only these pages have: the short answer in a box, cards, figures, folded parts.

const Ui := preload("res://scripts/ui/ui.gd")
const Text := preload("res://scripts/ui/markdown_text.gd")
const Figure := preload("res://scripts/ui/guide_figure.gd")
const Demos := preload("res://scripts/ui/guide_demos.gd")

const CARD := 198.0  # px a card is wide at least

var _folds: Array = []  # [its data, what opens and closes it, the box for its text]


## `page`: as docs.gd gives it, with only what holds for the player's version. `opts`: as Markdown.render() takes them.
static func render(page: Dictionary, how := {}) -> Control:
	var v := new()
	v.opts = how
	v.blocks = [{"t": "title", "text": page["title"]}, {"t": "lead", "text": page["lead"]}]
	if str(page.get("note", "")) != "":
		v.blocks.append({"t": "small", "text": page["note"]})
	v.blocks.append_array(page["blocks"])
	return v


func _block(b: Dictionary) -> int:
	if str(b["t"]) != "li":
		_list = null
	match str(b["t"]):
		"title":
			add_child(_text([[str(b["text"])]], Ui.TITLE, Ui.CAPTION, true))
		"lead":
			add_child(_narrow(_text(b["text"], Ui.LEAD, Ui.MUTED)))
		"small":
			add_child(Ui.label(str(b["text"]), Ui.SMALL, Ui.MUTED, true))
		"box":
			var v := _inner(b["blocks"])
			v.finish()
			add_child(Ui.panel("note", Ui.column([_text(b["title"], Ui.BODY, Ui.CAPTION, true), v], 6)))
			return 600
		"cards":
			add_child(_cards(b["cards"]))
		"fig":
			add_child(_figure(b))
		"fold":
			_fold(b)
		"next":
			var links := HFlowContainer.new()
			links.add_child(Ui.label("Read next", Ui.BODY, Ui.MUTED))
			for to: Array in b["to"]:
				links.add_child(Ui.button(str(to[0]), _follow.bind(str(to[1])), "dark"))
			for c: Control in links.get_children():
				c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			links.add_theme_constant_override("h_separation", 10)
			var space := MarginContainer.new()
			space.add_theme_constant_override("margin_top", 16)
			space.add_child(links)
			add_child(space)
		"note":
			add_child(Ui.panel("card", _text(b["text"])))
		_:
			return super(b)
	return 200


func _inner(what: Array) -> Control:
	var v: Control = (get_script() as GDScript).new()
	v._nested = true
	v.opts = opts
	v.blocks = what
	v.anchors = anchors
	v.found = found
	return v


## Two or three beside each other, all of one row equally high.
func _cards(list: Array) -> Control:
	var grid := GridContainer.new()
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for sep: String in ["h_separation", "v_separation"]:
		grid.add_theme_constant_override(sep, 10)
	grid.columns = 2
	for c: Dictionary in list:
		var words := Ui.column([Ui.title(str(c["title"])), Ui.label(str(c["about"]), Ui.SMALL, Ui.MUTED, true)], 2)
		var card := Ui.card_button(words, _follow.bind(str(c["to"])), "%s, %s" % [c["title"], c["about"]])
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.custom_minimum_size.x = CARD
		grid.add_child(card)
	var fit := func() -> void: grid.columns = clampi(int(size.x / (CARD + 10.0)), 1, 3)
	resized.connect(fit)
	return grid


func _figure(b: Dictionary) -> Control:
	var demo: Control = Demos.make(str(b["demo"])) if b.has("demo") else null
	var parts: Array = [demo if demo != null else Figure.new(b)]
	if b.has("caption"):
		parts.append(_narrow(_text(b["caption"], Ui.SMALL, Ui.MUTED)))
	return Ui.panel("deep", Ui.column(parts, 10))


# --- folded parts --------------------------------------------------------------------------------------------------

## What most players never need is one line until it is asked for, and is made only then.
func _fold(b: Dictionary) -> void:
	var open := Button.new()
	open.theme_type_variation = "Item"
	open.accessibility_name = "%s, %s" % [b["title"], b["about"]]
	open.custom_minimum_size.y = 58
	var arrow := Ui.label("▸", Ui.LEAD, Ui.CAPTION)
	var words := Ui.row([arrow, Ui.column([Ui.title(str(b["title"])), Ui.label(str(b["about"]), Ui.SMALL, Ui.MUTED)], 0)], 12)
	words.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 8)
	words.offset_left = 16
	for c: Control in [words] + words.find_children("*", "Control", true, false):
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	open.add_child(words)
	var room := MarginContainer.new()
	room.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	room.visible = false
	var turn := func() -> void:
		room.visible = not room.visible
		arrow.text = "▾" if room.visible else "▸"
		if room.visible and room.get_child_count() == 0:
			room.add_child(_inner(b["blocks"]))
	open.pressed.connect(turn)
	var all := MarginContainer.new()
	all.add_theme_constant_override("margin_top", 18)
	all.add_child(Ui.column([open, room], 12))
	add_child(all)
	anchors[str(b["anchor"])] = open
	_folds.append([b, turn, room])


## Opens every folded part (the pictures of the pages).
func unfold() -> void:
	for f: Array in _folds:
		if not (f[2] as Control).visible:
			(f[1] as Callable).call()


## Also into a folded part, which opens for it.
func scroll_to(anchor: String) -> bool:
	anchor = anchor.trim_prefix("#").to_lower()
	if super(anchor):
		return true
	for b: Dictionary in blocks:
		if str(b["t"]) == "fold" and _has(b["blocks"], anchor):
			_open_at(b, anchor)
			return true
	return false


static func _has(list: Array, anchor: String) -> bool:
	return list.any(func(b: Dictionary) -> bool: return str(b.get("anchor", "")) == anchor)


func _open_at(b: Dictionary, anchor: String) -> void:
	if not done:
		await built
	for f: Array in _folds:
		if f[0] == b:
			if not (f[2] as Control).visible:
				(f[1] as Callable).call()
			(f[2] as Control).get_child(0).call("scroll_to", anchor)


## Every heading for the list beside the page: [words, anchor].
static func contents(page: Dictionary) -> Array:
	var out: Array = []
	for b: Dictionary in page["blocks"]:
		if str(b["t"]) == "h" and int(b["level"]) == 2:
			out.append([Text.plain(b["text"]), str(b["anchor"])])
		elif str(b["t"]) == "fold":
			out.append([str(b["title"]), str(b["anchor"])])
	return out
