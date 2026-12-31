extends VBoxContainer
## What the catalogue offers on the Add-ons and Model packs pages, as cards to search through, and one entry in full. Its
## page sets `app`, `kind` and `part` (addons.gd or packs.gd). Kinds: "official", the Zenith team's add-ons; "addon" and
## "pack", the community's; "mod", the model packs for a Factorio mod: each with that mod's page and author, and marked
## as unofficial. Their versions are those of the packs' own releases (core/mod_models.gd).
##
## Nothing open: a grid of cards over the whole width. A press on one opens it: then the list is a narrow column at the
## left, with the open one marked, and the entry stands at its right; in a small window the entry has the whole width. The
## grid is only hidden meanwhile, so it is where it was afterwards. ui/entry_actions.gd has the buttons of an entry.

const Ui := preload("res://scripts/ui/ui.gd")
const Content := preload("res://scripts/core/content.gd")
const Catalog := preload("res://scripts/core/catalog.gd")
const GameMods := preload("res://scripts/core/game_mods.gd")
const Packs := preload("res://scripts/core/packs.gd")
const Item := preload("res://scripts/ui/item.gd")
const Motion := preload("res://scripts/ui/motion.gd")
const Actions := preload("res://scripts/ui/entry_actions.gd")

const MARKDOWN := "res://scripts/ui/markdown.gd"
const ISSUES := "https://github.com/Zenith-3D-Team/Zenith/issues/new"
## The page on how to send in an add-on or a pack: hub/SUBMITTING.md where players can read it. "" while that isn't public: then
## no button leads to it.
const SUBMITTING := ""
const CARD_WIDTH := 330
const LIST_WIDTH := 264  # of the list beside an open entry
const ROOMY := 740.0  # px of the page: with less, an open entry takes all of it
const UNOFFICIAL := "Unofficial placeholder, not made or endorsed by the mod's author."
const MODS_INTRO := "Unofficial placeholder models Zenith makes for popular Factorio mods. The mods belong to their authors, who neither made nor approved these. Get a mod itself in Factorio or on its page."
const NEWEST := 0  # the orders
const BY_NAME := 1
const YOURS := 2
const MOD_PICTURES := "res://assets/mods/%s.webp"
const MOD_BAR := 44  # the PLACEHOLDER bar on a card

var app: Control
var kind := "addon"
var part: Object

var _find: LineEdit
var _tag: OptionButton
var _sort: OptionButton
var _mine: Button  # only the mods the player has: for "mod"
var _fresh := {}  # ids marked "New": until the list is left
var _yours := {}  # core/game_mods.gd names()
var _check: Button
var _bar: HBoxContainer
var _all_packs: LinkButton  # to the models' page on GitHub: for "mod"
var _filling := 0
var _list: Control
var _grid: GridContainer
var _split: HBoxContainer  # while an entry is open: the list beside it, and the entry
var _side: Control
var _side_scroll: ScrollContainer
var _names: VBoxContainer
var _cards: Array[Button] = []  # what opens an entry: the grid's cards, and the list's beside an open one
var _items: Array[Button] = []
var _acts: Actions
var _none: Label
var _none_box: VBoxContainer
var _clear: Button
var _send: Button
var _detail: Control
var _detail_head: VBoxContainer
var _detail_scroll: ScrollContainer
var _detail_text: VBoxContainer
var _close: Button
var _foot: Label
var _open := ""  # the id shown in full
var _have: Array = []  # what is installed, read once a refill
var _text: Control  # the open entry's description
var _place := -1  # where the open entry was scrolled to before it was filled again, until it is there again
var _settling := 0  # the frames until then
var _due := false
var _picture_row: Control
var _picture_list: Array = []
var _picture_state := {}  # sha256 -> its Texture2D, "loading" or "missing", for the open entry
var _asked_pictures := false  # by the button


## The tabs over an Installed list and this: [the row, a function that opens one by its number].
static func tabs(names: Array, open: Callable) -> HBoxContainer:
	var group := ButtonGroup.new()
	var row := Ui.row([], 4)
	for i in names.size():
		var b := Ui.button(str(names[i]), open.bind(i))
		b.theme_type_variation = "Nav"
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = i == 0
		row.add_child(b)
	Ui.strip(row)
	return row


## Fills a list again without the keyboard losing its place: controls marked with name_control() keep the focus. One that
## isn't there any more ("<item>/use") hands it to the next control of its item, else to the first in the list.
static func refill(root: Node, fill: Callable) -> void:
	var viewport := root.get_viewport() if root.is_inside_tree() else null
	var had := viewport.gui_get_focus_owner() if viewport != null else null
	var key := str(had.get_meta("focus_key", "")) if had != null and root.is_ancestor_of(had) else ""
	var hidden := had != null and not had.has_focus(true)  # no ring is drawn while the mouse is used
	fill.call()
	if key == "" or viewport.gui_get_focus_owner() != null:
		return
	var all := root.find_children("*", "Control", true, false)
	for c in all:
		if str(c.get_meta("focus_key", "")) == key and (c as Control).is_visible_in_tree():  # not a hidden card's for the open entry's
			# The button that was used can be greyed out now (Up on the top pack): the next one in its row then.
			var to := c as Control
			if to is BaseButton and (to as BaseButton).disabled:
				to = to.find_next_valid_focus()
			if to != null:
				to.grab_focus(hidden)
			return
	for item in [key.get_base_dir() + "/", ""]:
		for c: Control in all:
			if c.has_meta("focus_key") and str(c.get_meta("focus_key")).begins_with(item) and c.is_visible_in_tree() \
					and not (c is BaseButton and (c as BaseButton).disabled):
				c.grab_focus(hidden)
				return


static func name_control(c: Control, key: String) -> Control:
	c.set_meta("focus_key", key)
	return c


## "By the Zenith team", in the colour of a mark.
static func team_mark() -> Label:
	return Ui.label("By the Zenith team", Ui.SMALL, Ui.GOOD)


## One wrapped line of smaller facts: "Version 1.2 · by somebody · GPL-3.0".
static func facts(bits: Array) -> Label:
	var there := PackedStringArray()
	for b: Variant in bits:
		if str(b) != "":
			there.append(str(b))
	return Ui.label(" · ".join(there), Ui.SMALL, Ui.MUTED, true)


## What an install, an update or a switch answered, for the player. A failed download was said by the window itself.
static func say(to: Control, why: String, good: String) -> bool:
	if why == "":
		if good != "":
			to.call("toast", good, "good")
		return true
	if not why.begins_with(Content.NOT_FETCHED):
		to.call("toast", why, "bad")
	return false


func start(a: Control, k: String, p: Object) -> void:
	app = a
	kind = k
	part = p
	_acts = Actions.new(a, p, not _is_addon())
	_acts.stale.connect(refresh)
	_acts.done.connect(func(why: String, good: String) -> void:
		say(app, why, good)
		refresh())
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 10)
	_find = LineEdit.new()
	_find.placeholder_text = {"pack": "Search model packs", "mod": "Search mods"}.get(kind, "Search add-ons")
	_find.accessibility_name = _find.placeholder_text
	_find.clear_button_enabled = true
	_find.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_find.text_changed.connect(func(_t: String) -> void: fill())
	_tag = OptionButton.new()
	_tag.tooltip_text = "Show only one kind"
	_tag.accessibility_name = "Kind"
	_tag.item_selected.connect(func(_i: int) -> void: fill())
	_sort = OptionButton.new()
	_sort.accessibility_name = "Order"
	if kind == "mod":
		_sort.add_item("Your mods first", YOURS)
	_sort.add_item("Newest first", NEWEST)
	_sort.add_item("By name", BY_NAME)
	_sort.item_selected.connect(func(_i: int) -> void: fill())
	_check = Ui.button("Check for updates", _on_check, "normal", "Asks GitHub for the newest versions of these models" if kind == "mod" else "Asks the online catalogue for its newest list")
	_bar = Ui.row([_find, _tag, _sort, _check])
	if kind == "mod":
		_mine = Ui.button("Only my mods", fill, "normal", "Shows only the models for mods that are in your Factorio")
		_mine.toggle_mode = true
		_bar.add_child(_mine)
		_bar.move_child(_mine, 1)
	add_child(_bar)

	var s := Ui.page_list()
	_list = s[0]
	_grid = GridContainer.new()
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 10)
	_grid.add_theme_constant_override("v_separation", 10)
	_none = Ui.empty("", "addons" if _is_addon() else "packs")
	_clear = Ui.button("Show everything", _on_clear, "normal", "Empties the search")
	_send = Ui.button("Send in your %s" % ("pack" if kind == "pack" else "add-on"), _browse.bind(SUBMITTING), "normal", "Opens the page about it on GitHub in your browser")
	var buttons := Ui.row([_clear, _send])
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	_none_box = Ui.column([_none, buttons])
	if kind == "mod":
		_all_packs = _link("All of them on GitHub, with every credit", "", _on_all_packs)
		_all_packs.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		(s[1] as Control).add_child(Ui.column([Ui.label(MODS_INTRO, Ui.BODY, Ui.MUTED, true), _all_packs], 4))
	(s[1] as Control).add_child(_grid)
	(s[1] as Control).add_child(_none_box)
	add_child(_list)
	_list.resized.connect(_set_columns)
	_build_split()
	_foot = Ui.label("", Ui.SMALL, Ui.MUTED, true)
	add_child(_foot)
	for o: Object in [app.get("catalog"), part, app.get("installs"), app.get("game")] + ([] if _is_addon() else [app.get("addons")]):  # (a pack can wait for its add-on)
		if o != null and o.has_signal("changed"):
			o.connect("changed", refresh)


func _build_split() -> void:
	var left := Ui.scroll_list(7)
	_side_scroll = left[0]
	_names = left[1]
	_side = Ui.panel("deep", _side_scroll)
	_side.custom_minimum_size.x = LIST_WIDTH
	_detail_head = Ui.column([], 6)
	var right := Ui.scroll_list(12)
	_detail_scroll = right[0]
	_detail_text = right[1]
	_detail = Ui.panel("frame", Ui.column([_detail_head, _detail_scroll], 12))
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_split = Ui.row([_side, _detail], 12)
	_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_split.visible = false
	add_child(_split)
	resized.connect(_arrange)
	tree_entered.connect(_watch_focus)
	tree_exiting.connect(func() -> void: get_viewport().gui_focus_changed.disconnect(_on_focus))
	if is_inside_tree():
		_watch_focus()


func _watch_focus() -> void:
	get_viewport().gui_focus_changed.connect(_on_focus)


## What the keyboard comes to is scrolled into sight. Not what the mouse presses: it would move away under it.
func _on_focus(to: Control) -> void:
	if is_visible_in_tree() and is_ancestor_of(to) and to.has_focus(true):
		_into_sight(to)


func _into_sight(what: Control) -> void:
	await get_tree().process_frame  # what was made just now has its place then
	if is_instance_valid(what) and what.is_visible_in_tree():
		for s: ScrollContainer in [_list, _side_scroll, _detail_scroll]:
			if s.is_ancestor_of(what):
				s.ensure_control_visible(what)


## Which of the grid, the list beside an entry and the entry there is room for.
func _arrange() -> void:
	var open := _open != ""
	var roomy := size.x >= ROOMY
	_list.visible = not open
	_split.visible = open
	_side.visible = roomy
	_bar.visible = roomy or not open
	if _close != null and is_instance_valid(_close):
		_close.text = "Close" if roomy else "Back to the list"


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN and _mine != null:  # a mod may have been installed in Factorio meanwhile
		refresh()
	elif what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		_fresh.clear()


func _set_columns() -> void:
	_grid.columns = maxi(1, int(_list.size.x) / CARD_WIDTH)


## Called when the page is shown and whenever something changed: once at the end of the frame, however often it is asked.
func refresh() -> void:
	if not _due:
		_due = true
		_refresh.call_deferred()


func _refresh() -> void:
	_due = false
	if not is_visible_in_tree():
		return
	if kind == "mod":
		_yours = GameMods.names(app.get("factorio"))
	_fill_tags()
	_check.visible = app.get("catalog") != null and (kind == "mod" or str(app.get("catalog").call("url")) != "")
	if kind == "mod":
		var page := _models_page()
		_all_packs.visible = page != ""
		_all_packs.tooltip_text = "Opens the page in your browser: " + page
	_foot.text = _source_text()
	if _open != "":
		show_entry(_open)
	else:
		_arrange()
		fill()


## The page of the release the models come from, or "" while there is none.
func _models_page() -> String:
	return str(app.get("catalog").get("mod_models").call("web_page")) if app.get("catalog") != null else ""


func _on_all_packs() -> void:
	_browse(_models_page())


func _entries() -> Array:
	if app.get("catalog") == null:
		return []
	var all: Array = app.get("catalog").call("entries", _catalog_kind())
	return all.filter(func(e: Dictionary) -> bool: return kind_of(e) == kind)


## Which list an entry is in.
static func kind_of(e: Dictionary) -> String:
	if str(e["kind"]) == "pack":
		return "pack" if _mods(e).is_empty() else "mod"
	return "official" if is_team(e) else "addon"


static func is_team(e: Dictionary) -> bool:
	return e.get("team") is bool and e["team"]


func _is_addon() -> bool:
	return kind in ["official", "addon"]


## The community's tab says so until there is something in it.
func tab_name() -> String:
	return "Community (WIP)" if _entries().is_empty() else "Community"


func _catalog_kind() -> String:
	return "addon" if _is_addon() else "pack"


## The Factorio mods an entry's models are for: [{mod, title, author, licence}], the main one first.
static func _mods(e: Dictionary) -> Array:
	return Catalog._array(e.get("made_for"))


func _fill_tags() -> void:
	var now := _tag.get_item_text(_tag.selected) if _tag.selected > 0 else ""
	var tags := {}
	for e: Dictionary in _entries():
		for t: Variant in Catalog._array(e.get("tags")):
			tags[str(t).capitalize()] = true
	var names := tags.keys()
	names.sort()
	_tag.clear()
	_tag.add_item("Everything")
	for n: String in names:
		_tag.add_item(n)
		if n == now:
			_tag.select(_tag.item_count - 1)


func _source_text() -> String:
	if app.get("catalog") == null:
		return ""
	var s: Dictionary = app.get("catalog").call("status")
	var from: String = {"online": "This list is from the online catalogue", "cached": "This list was kept from your last check",
		"shipped": "This list came with the launcher"}.get(str(s["source"]), "")
	var made := int(s["generated"])
	var text := from + (", last changed on %s." % _day(made) if made > 0 else ".")
	if kind == "mod" and _models_page() != "":
		text += " The versions are from GitHub."
	return text + (" " + str(s["error"]) if str(s["error"]) != "" and not str(s["error"]).contains("came with") else "")


static func _day(unix: int) -> String:
	var d := Time.get_date_dict_from_unix_time(unix)
	return "%d %s %d" % [d["day"], ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][int(d["month"]) - 1], d["year"]]


static func _day_of(date: Variant) -> String:
	return _day(int(Time.get_unix_time_from_datetime_string(str(date)))) if str(date).length() == 10 else ""


func _on_check() -> void:
	_check.disabled = true
	_check.text = "Checking…"
	var done: Callable = app.call("busy", "Looking for new entries") if app.has_method("busy") else func() -> void: pass
	var models := ""
	if kind == "mod":
		models = await app.get("catalog").get("mod_models").call("refresh", true)
	var why: String = await app.get("catalog").call("refresh", true)
	done.call()
	_check.disabled = false
	_check.text = "Check for updates"
	if models != "" and why == "":
		app.call("toast", models, "warn")  # nothing is broken: the list stays as it was
	else:
		say(app, why, "The list is up to date.")
	refresh()


# --- the cards -------------------------------------------------------------------------------------------------------

func fill() -> void:
	refill(self, _fill)


func _fill() -> void:
	_read_have()
	if kind == "mod" and app.get("catalog") != null and is_visible_in_tree():
		var new: Array = app.get("catalog").call("new_mods")
		for e: Dictionary in new:
			_fresh[str(e["id"])] = true
		app.get("catalog").call("see_mods", new)
	var all := _entries()
	var words := _find.text.strip_edges().to_lower().split(" ", false)
	var tag := _tag.get_item_text(_tag.selected) if _tag.selected > 0 else ""
	var shown := all.filter(func(e: Dictionary) -> bool: return _matches(e, words, tag))
	if kind == "mod":
		_mine.visible = not all.is_empty()
		if _mine.button_pressed:
			shown = shown.filter(_is_yours)
	var order := _sort.get_selected_id()
	if order != BY_NAME:
		shown.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			if order == YOURS and _is_yours(a) != _is_yours(b):
				return _is_yours(a)
			var da := _released(a)
			var db := _released(b)
			return da > db if da != db else str(a["name"]).naturalnocasecmp_to(str(b["name"])) < 0)
	else:
		shown.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a["name"]).naturalnocasecmp_to(str(b["name"])) < 0)
	if _open != "":
		_fill_names(shown)
	else:
		_fill_grid(shown)
	_none_box.visible = shown.is_empty()
	_clear.visible = not all.is_empty()
	_grid.visible = not shown.is_empty()
	for c: Control in [_find, _tag, _sort, _foot]:
		c.visible = not all.is_empty()
	_tag.visible = _tag.item_count > 2  # one kind is no choice
	_send.visible = kind in ["addon", "pack"] and SUBMITTING != ""
	if kind == "mod":
		_none.text = "There are no models for mods in this list." if all.is_empty() \
			else "None of these mods is in your Factorio." if _mine.button_pressed and words.is_empty() and tag == "" else "No mod matches your search."
	elif kind == "official":
		_none.text = "No add-on matches your search." if not all.is_empty() else "There are no add-ons in this list."
	elif all.is_empty():
		_none.text = ("Community model packs are still a work in progress.\nPacks by other players will be here. %s" if kind == "pack"
			else "Community add-ons are still a work in progress.\nAdd-ons by other players will be here. Zenith's own are under Official. %s") % invitation()
	else:
		_none.text = "No %s matches your search.\n%s" % ["model pack" if kind == "pack" else "add-on", invitation()]


func _fill_grid(shown: Array) -> void:
	Ui.clear(_grid)
	_cards.clear()
	_set_columns()
	_filling += 1
	for e: Dictionary in shown:
		_grid.add_child(_card(e))
	if kind == "mod":
		_show_mod_pictures(_filling)


## The list beside an open entry: a name, and what matters of it for choosing the next.
func _fill_names(shown: Array) -> void:
	Ui.clear(_names)
	_items.clear()
	var group := ButtonGroup.new()
	for e: Dictionary in shown:
		var id := str(e["id"])
		var have := _installed(e)
		var state := _acts.state(e, have)
		var b := Item.new(name_of(e), _acts.short_state(e, have) if have.is_empty() else _acts.short_version(have), show_entry.bind(id))
		if not have.is_empty():
			b.word(_acts.short_state(e, have),
				Ui.GOOD if state == "On" else Ui.MUTED if state == "Off" else Ui.WARN)
		if _acts.can_update(e, have):
			b.beside(Ui.badge("Update", Ui.WARN))
			b.accessibility_description = _acts.newer(e, have)
		elif _fresh.has(id):
			b.beside(Ui.badge("New", Ui.ACCENT))
			b.accessibility_description = "New"
		b.toggle_mode = true
		b.button_group = group
		b.set_pressed_no_signal(id == _open)
		b.gui_input.connect(_on_list_key.bind(b))
		b.set_meta("entry", id)
		name_control(b, id + "/open")
		_items.append(b)
		_names.add_child(b)
	if shown.is_empty():
		_names.add_child(Ui.label("Nothing matches your search.", Ui.BODY, Ui.MUTED, true))
		_names.add_child(name_control(Ui.button("Show everything", _on_clear, "normal", "Empties the search"), "everything"))


## Up and down in the list beside an entry go to the next one and open it; page up and page down move its text.
func _on_list_key(event: InputEvent, from: Button) -> void:
	var page := int(event.is_action_pressed("ui_page_down", true)) - int(event.is_action_pressed("ui_page_up", true))
	if page != 0:
		_detail_scroll.scroll_vertical += int(page * _detail_scroll.size.y * 0.85)
		from.accept_event()
		return
	var to := _next(_items, from, int(event.is_action_pressed("ui_down", true)) - int(event.is_action_pressed("ui_up", true)))
	if to != null:
		from.accept_event()
		to.grab_focus()
		show_entry(str(to.get_meta("entry")))


## The arrows in the grid go from card to card, past the buttons on them, which Tab reaches.
func _on_card_key(event: InputEvent, from: Button) -> void:
	var down := int(event.is_action_pressed("ui_down", true)) - int(event.is_action_pressed("ui_up", true))
	var right := int(event.is_action_pressed("ui_right", true)) - int(event.is_action_pressed("ui_left", true))
	var to := _next(_cards, from, down * _grid.columns + right)
	if to != null:
		from.accept_event()
		to.grab_focus()


## The one `by` places on from another, or null where there is none (Up from the first goes to the search then).
static func _next(all: Array[Button], from: Button, by: int) -> Button:
	var at := all.find(from) + by
	return all[at] if by != 0 and at >= 0 and at < all.size() else null


## A mod's models are marked as placeholders beside their name, so it isn't said in that too.
func name_of(e: Dictionary) -> String:
	return str(e["name"]).trim_suffix(" (placeholder)") if kind == "mod" else str(e["name"])


static func invitation() -> String:
	return "If you make one, you can send it in, and it is shown here after a review." if SUBMITTING != "" else "Sending in your own isn't open yet."


## Whether the player's Factorio has one of the mods an entry is for.
func _is_yours(e: Dictionary) -> bool:
	return _mods(e).any(func(m: Dictionary) -> bool: return _yours.has(str(m["mod"])))


static func _released(e: Dictionary) -> String:
	return str(e["versions"][0].get("released", "")) if not (e["versions"] as Array).is_empty() else ""


## The whole list from its top, whatever was open or searched for.
func show_all() -> void:
	close_entry()
	_find.text = ""
	_tag.select(0)
	_mine.set_pressed_no_signal(false)
	(_list as ScrollContainer).scroll_vertical = 0
	refresh()


func _on_clear() -> void:
	_find.text = ""
	_tag.select(0)
	if _mine != null:
		_mine.set_pressed_no_signal(false)
	fill()
	_find.grab_focus()


static func _matches(e: Dictionary, words: PackedStringArray, tag: String) -> bool:
	var tags := PackedStringArray()
	for t: Variant in Catalog._array(e.get("tags")):
		tags.append(str(t))
	if tag != "" and not Array(tags).any(func(t: String) -> bool: return t.capitalize() == tag):
		return false
	var mods := " ".join(PackedStringArray(_mods(e).map(func(m: Dictionary) -> String: return "%s %s %s" % [m["mod"], m["title"], m["author"]])))
	var text := ("%s %s %s %s %s" % [e["name"], e["author"], e["summary"], " ".join(tags), mods]).to_lower()
	for w in words:
		if not text.contains(w):
			return false
	return true


func _card(e: Dictionary) -> Control:
	var id := str(e["id"])
	var have := _installed(e)
	var head := Ui.heading(name_of(e), Ui.LEAD)
	head.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var summary := Ui.label(str(e["summary"]), Ui.BODY, Ui.TEXT, true)
	summary.size_flags_vertical = Control.SIZE_EXPAND_FILL
	summary.max_lines_visible = 3
	summary.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var top: Control = head
	if _fresh.has(id):
		head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top = Ui.row([head, Ui.badge("New", Ui.ACCENT)])
	var col := Ui.column([top, summary], 6)
	if kind == "mod":
		_make_mod_card(col, e)
	else:
		var by := team_mark() if is_team(e) else Ui.label("By " + str(e["author"]), Ui.SMALL, Ui.MUTED)
		by.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		col.add_child(by)
		col.move_child(by, 1)
	var said := _version_line(e, have)
	if said != null:
		col.add_child(said)
	var row := Ui.row([_acts.state_label(e, have)])
	var on := _acts.switch_of(e, have)
	if on != null:
		row.add_child(on)
		row.move_child(on, 0)
	for b: Button in [_acts.install_of(e, have), _acts.uninstall_of(e, have)]:
		if b != null:
			row.add_child(b)
	col.add_child(row)
	var p := Ui.open_card(col, show_entry.bind(id), "%s, %sdetails" % [name_of(e), "new, " if _fresh.has(id) else ""])
	var whole := p.get_child(0) as Button
	whole.gui_input.connect(_on_card_key.bind(whole))
	name_control(whole, id + "/open")
	_cards.append(whole)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.custom_minimum_size = Vector2(CARD_WIDTH - 40, 158)
	return p


## "Version 0.7.0 · came with Zenith   0.8.0 is newer", or null for one without a version yet.
func _version_line(e: Dictionary, have: Dictionary) -> Control:
	var version := _acts.version(e, have)
	if version == "":
		return null
	var line := HFlowContainer.new()
	line.add_theme_constant_override("h_separation", 10)
	line.add_theme_constant_override("v_separation", 0)
	line.add_child(Ui.label(version, Ui.SMALL, Ui.MUTED))
	if _acts.newer(e, have) != "":
		line.add_child(Ui.label(_acts.newer(e, have), Ui.SMALL, Ui.WARN))
	return line


## A mod's card: a picture of the models over its name, the mod's page and author in the place of ours, and the mark.
func _make_mod_card(col: VBoxContainer, e: Dictionary) -> void:
	# Every author once, with the first of the mods that is theirs; the entry in full has all the mods.
	var credits := Ui.column([], 0)
	var named := {}
	for m: Dictionary in _mods(e):
		if not named.has(m["author"]):
			credits.add_child(mod_credit(m, "For the mod" if named.is_empty() else "and", "%s/mod%d" % [str(e["id"]), named.size()]))
			named[m["author"]] = true
	col.add_child(credits)
	col.move_child(credits, 1)
	var mark := Ui.label(UNOFFICIAL, Ui.SMALL, Ui.WARN, true)
	col.add_child(mark)
	col.move_child(mark, 2)
	if _is_yours(e):
		var there := Ui.label("In your Factorio", Ui.SMALL, Ui.GOOD)
		col.add_child(there)
		col.move_child(there, 1)
	var picture := TextureRect.new()
	picture.set_meta("mod_picture", str(e["id"]))
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	picture.custom_minimum_size.y = 130
	# The picture is cut to the card's shape, so the bar is above it and not in it. Its own sides are cut, never its words.
	var bar := TextureRect.new()
	bar.texture = _mod_picture("placeholder-bar")
	bar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bar.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bar.custom_minimum_size.y = MOD_BAR
	var both := Ui.column([bar, picture], 0)
	col.add_child(both)
	col.move_child(both, 0)


## "For the mod Cargo Ships by schnurrebutz": the name opens the mod's page on Factorio's mod portal.
static func mod_credit(m: Dictionary, before: String, key: String) -> HFlowContainer:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 5)
	row.add_theme_constant_override("v_separation", 0)
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	if before != "":
		row.add_child(Ui.label(before, Ui.SMALL, Ui.MUTED))
	var page := Catalog.mod_page(str(m["mod"]))
	row.add_child(name_control(_link(str(m["title"]), "Opens the mod's page in your browser: " + page, func() -> void: OS.shell_open(page)), key))
	row.add_child(Ui.short_line("by " + str(m["author"]), Ui.SMALL, Ui.MUTED))  # (some mods have many authors)
	return row


static func _link(text: String, tip: String, action: Callable) -> LinkButton:
	var link := LinkButton.new()
	link.text = text
	link.tooltip_text = tip
	link.add_theme_font_size_override("font_size", Ui.SMALL)
	link.add_theme_color_override("font_color", Ui.LINK)
	link.pressed.connect(action)
	return link


## The cards' pictures, which the launcher comes with: one a frame, so that opening the list never waits for them.
func _show_mod_pictures(filling: int) -> void:
	for p in _grid.find_children("*", "TextureRect", true, false).filter(func(n: Node) -> bool: return n.has_meta("mod_picture")):
		await get_tree().process_frame
		if filling != _filling or not is_instance_valid(p):
			return
		var t := _mod_picture(str(p.get_meta("mod_picture", "")) + "-card")
		(p as TextureRect).texture = t
		(p.get_parent() as Control).visible = t != null


static func _mod_picture(id: String) -> Texture2D:
	return load(MOD_PICTURES % id) as Texture2D if Content.valid_id(id) and ResourceLoader.exists(MOD_PICTURES % id) else null


func _read_have() -> void:
	_have = part.call("list" if _is_addon() else "everything")


func _installed(e: Dictionary) -> Dictionary:
	return part.call("find", _have, str(e["id"]))


# --- one entry in full -----------------------------------------------------------------------------------------------

## Back to the grid, where it was; the keyboard goes to the card of what was open.
func close_entry() -> void:
	var id := _open
	if id == "":
		return
	var hidden := _hidden_ring()
	_open = ""
	_arrange()
	fill()
	for b in _cards:
		if str(b.get_meta("focus_key", "")) == id + "/open":
			b.grab_focus(hidden)


## Whether the mouse is used rather than the keyboard: then a focus is given without its ring.
func _hidden_ring() -> bool:
	var has := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	return has == null or not has.has_focus(true)


func _unhandled_input(event: InputEvent) -> void:
	if _open != "" and is_visible_in_tree() and event.is_action_pressed("ui_cancel"):
		close_entry()
		get_viewport().set_input_as_handled()


func show_entry(id: String) -> void:
	var e: Dictionary = app.get("catalog").call("entry", _catalog_kind(), id)
	if e.is_empty():
		app.call("toast", "This one isn't in the catalogue any more.", "warn")
		close_entry()
		return
	var was := _open
	_open = str(e["id"])
	if was == _open:  # what is there now
		if _place < 0:
			_place = _detail_scroll.scroll_vertical
		refill(self, func() -> void:
			_fill()
			_fill_entry(e))
		_settling = 3  # the containers place it at the end of a frame, and labels get their height one later
		set_process(true)
		return
	_place = -1
	var hidden := _hidden_ring()
	_picture_state = {}
	_asked_pictures = false
	if was == "":
		_arrange()
		_fill()
	else:
		_read_have()
		for b in _items:
			b.set_pressed_no_signal(str(b.get_meta("entry")) == _open)
			b.queue_redraw()
	_fill_entry(e)
	_detail_scroll.scroll_vertical = 0
	if was == "":
		Motion.appear(_detail, Vector2(16, 0))
		var to: Control = _close
		for b in _items:
			if b.button_pressed and _side.visible:
				to = b
				_into_sight(b)
		to.grab_focus(hidden)


## The entry was filled again: down to where it was, once its text is all there. A long one takes some frames, and until
## then there is less to scroll.
func _process(_delta: float) -> void:
	if _place >= 0 and _text.get("done") == false:  # (ui/markdown.gd View; a label has no such thing)
		return
	_settling -= 1
	if _settling > 0:
		return
	if _place >= 0:
		_detail_scroll.scroll_vertical = _place
		_place = -1
	set_process(false)


func _fill_entry(e: Dictionary) -> void:
	Ui.clear(_detail_head)
	Ui.clear(_detail_text)
	var col := _detail_text
	var have := _installed(e)
	var latest: Dictionary = e["latest"]
	var team := is_team(e)
	var title := Ui.heading(name_of(e))
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_close = Ui.button("Close", close_entry, "dark", "Back to the list (Esc)")
	_close.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	name_control(_close, "close")
	var by := Ui.row([Ui.label(("Models by " if kind == "mod" else "By ") + ("the Zenith team" if kind == "mod" and team else str(e["author"])), Ui.BODY, Ui.MUTED)], 14)
	if team and kind != "mod":
		by.add_child(team_mark())
	_detail_head.add_child(Ui.row([title, _close]))
	_detail_head.add_child(by)
	var said := _version_line(e, have)
	if said != null:
		_detail_head.add_child(said)
	_detail_head.add_child(_entry_buttons(e, have))
	if Actions.reason(have) != "":
		_detail_head.add_child(Ui.label(Actions.reason(have), Ui.BODY, Ui.BAD if str(have["problem"]) != "" else Ui.TEXT, true))
	_arrange()
	if have.is_empty() and str(e["why"]) != "":  # first: a mod's names and picture fill the page
		col.add_child(Ui.note(str(e["why"])))
	elif not _is_addon() and str(part.call("folder")) == "":
		col.add_child(Ui.note("Install Zenith first: a model pack goes into its folder.", Ui.button("Open Versions", func() -> void: app.call("open_page", "versions"))))
	if kind == "mod":
		_fill_mod(col, e)
	var pictures := Catalog._array(e.get("pictures")).filter(app.get("catalog").own_picture)
	if not pictures.is_empty():
		col.add_child(_pictures(pictures))
	var text := str(e.get("description", ""))
	if ResourceLoader.exists(MARKDOWN):
		_text = (load(MARKDOWN) as GDScript).call("render", text)
	else:
		_text = Ui.label(text, Ui.BODY, Ui.TEXT, true)
	col.add_child(_text)
	if _is_addon():
		col.add_child(Ui.label("An add-on is a program and runs with the same rights as Zenith. It is installed switched off, and does nothing until you switch it on.",
			Ui.SMALL, Ui.MUTED, true))
	var size_of := Ui.size_text(int(latest["size"])) + " to download" if not latest.is_empty() else ""
	col.add_child(facts(["Licence " + str(e["licence"]), size_of]))
	var links := HFlowContainer.new()
	links.add_theme_constant_override("h_separation", Ui.GAP)
	links.add_theme_constant_override("v_separation", Ui.GAP)
	if Catalog.web_url(e.get("homepage")) != "" and (kind != "mod" or not (e["versions"] as Array).is_empty()):  # the models' page is there from their first release
		links.add_child(name_control(Ui.button("Open its web page", _browse.bind(str(e["homepage"])), "dark", str(e["homepage"])), "home"))
	links.add_child(name_control(Ui.button("Report this add-on" if _is_addon() else "Report this pack", _on_report.bind(e), "dark",
		"Opens a new issue on Zenith's GitHub page in your browser"), "report"))
	col.add_child(links)
	if not (e["versions"] as Array).is_empty():
		col.add_child(Ui.heading("Versions", Ui.LEAD))
	for v: Dictionary in e["versions"]:
		var fits := "needs Zenith %s or newer" % str(v["zenith_min"]) if str(v.get("zenith_min", "")) != "" else ""
		if str(v.get("zenith_max", "")) != "":
			fits += (", " if fits != "" else "") + "up to %s" % str(v["zenith_max"])
		var number := Ui.row([Ui.label(str(v["version"]), Ui.BODY, Ui.CAPTION)], 10)
		if not have.is_empty() and Content.compare_versions(str(v["version"]), str(have["version"])) == 0:
			number.add_child(Ui.label("Installed", Ui.SMALL, Ui.GOOD))
		col.add_child(Ui.column([number, facts([_day_of(v.get("released", "")), fits]),
			Ui.label(str(v.get("changes", "")), Ui.BODY, Ui.TEXT, true)], 2))


## What can be done with the open entry, under its name.
func _entry_buttons(e: Dictionary, have: Dictionary) -> Control:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", Ui.GAP)
	row.add_theme_constant_override("v_separation", Ui.GAP)
	var on := _acts.switch_of(e, have)
	if on != null:
		row.add_child(on)
	if have.is_empty() and str(e["why"]) != "":  # the note under it says why
		return row
	var state := _acts.state_label(e, have)
	state.autowrap_mode = TextServer.AUTOWRAP_OFF
	state.custom_minimum_size.x = 24
	state.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	state.size_flags_horizontal = Control.SIZE_FILL
	row.add_child(state)
	for b: Button in [_acts.install_of(e, have), _acts.uninstall_of(e, have)]:
		if b != null:
			row.add_child(b)
	var pack := "" if have.is_empty() or str(have["problem"]) != "" or have.has("waits_for") else str(have["id"])
	if pack != "" and _is_addon():
		pack = Packs.ADDON_PREFIX + pack if str(have["model_pack"]) != "" and bool(have["on"]) and Packs.is_recent(app) else ""
	if pack != "":
		row.add_child(name_control(Ui.button("View models", func() -> void: app.call("open_page", "packs", {"models": pack}), "normal", "See everything in it, and choose what is used"), "models"))
	return row


## What only a mod's models have: whose the mods are, that these aren't official, and the picture.
func _fill_mod(col: VBoxContainer, e: Dictionary) -> void:
	col.add_child(Ui.note(UNOFFICIAL))
	var mods := _mods(e)
	col.add_child(Ui.heading("Made for the mod" if mods.size() == 1 else "Made for these mods", Ui.LEAD))
	for i in mods.size():
		var m: Dictionary = mods[i]
		var line := mod_credit(m, "", "%s/mod%d" % [str(e["id"]), i])
		line.add_child(Ui.label("· " + str(m["licence"]), Ui.SMALL, Ui.MUTED))
		col.add_child(line)
	var t := _mod_picture(str(e["id"]))
	if t != null:
		var r := _picture(t)
		r.custom_minimum_size = Vector2(0, minf(420.0, t.get_height()))
		r.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		col.add_child(r)


func _browse(address: String) -> void:
	OS.shell_open(address)


## The entry's name goes into the issue, nothing about the player.
func _on_report(e: Dictionary) -> void:
	var what := "add-on" if _is_addon() else "model pack"
	var version := str(e["versions"][0]["version"]) if not (e["versions"] as Array).is_empty() else "not released"
	_browse("%s?title=%s&body=%s" % [ISSUES, ("%s: %s" % [{"official": "Add-on", "mod": "Model pack"}.get(kind, "Community " + what), str(e["name"])]).uri_encode(),
		("About the %s \"%s\" (%s, %s) in the launcher's catalogue.\n\nWhat is wrong with it:\n" % [what, str(e["name"]), str(e["id"]), version]).uri_encode()])


## The entry's pictures. They stay while it is open: a refresh of the page shows what is there and asks for nothing
## again. Opening one takes those kept from before, and asks the host if the launcher may ask by itself; else a button
## does.
func _pictures(list: Array) -> Control:
	_picture_list = list
	_picture_row = HFlowContainer.new()
	_picture_row.add_theme_constant_override("h_separation", 10)
	_picture_row.add_theme_constant_override("v_separation", 10)
	_fill_pictures()
	if list.any(func(p: Dictionary) -> bool: return not _picture_state.has(str(p["sha256"]))):
		_load_pictures.call_deferred(_open, list, false)
	return _picture_row


func _fill_pictures() -> void:
	Ui.clear(_picture_row)
	var loading := false
	var missing := false
	for p: Dictionary in _picture_list:
		var state: Variant = _picture_state.get(str(p["sha256"]), "loading")
		if state is Texture2D:
			_picture_row.add_child(_picture(state))
		elif str(state) == "loading":
			loading = true
		else:
			missing = true
	if loading:
		_picture_row.add_child(Ui.label("Loading the pictures…", Ui.SMALL, Ui.MUTED))
	elif missing:
		var tried := _asked_pictures or bool(app.get("net").call("allowed", false))
		if tried:
			_picture_row.add_child(Ui.label("Not all pictures could be loaded.", Ui.SMALL, Ui.MUTED))
		_picture_row.add_child(name_control(Ui.button("Try again" if tried else "Show pictures", _on_show_pictures, "dark",
			"Downloads this entry's pictures from the catalogue's host"), "pictures"))


static func _picture(t: Texture2D) -> TextureRect:
	var r := TextureRect.new()
	r.texture = t
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.custom_minimum_size = Vector2(320.0, 320.0 * t.get_height() / maxf(1.0, t.get_width()))
	return r


func _on_show_pictures() -> void:
	_asked_pictures = true
	_load_pictures(_open, _picture_list, true)


func _load_pictures(id: String, list: Array, manual: bool) -> void:
	var todo: Array = []
	for p: Dictionary in list:
		var state: Variant = _picture_state.get(str(p["sha256"]))
		if state == null or (manual and state is String and str(state) == "missing"):
			_picture_state[str(p["sha256"])] = "loading"
			todo.append(p)
	for p: Dictionary in todo:
		var t: Texture2D = await app.get("catalog").call("picture", p, manual)
		if _open != id:
			return  # another entry is open: its pictures have the place now
		_picture_state[str(p["sha256"])] = t if t != null else "missing"
		if is_instance_valid(_picture_row):
			refill(self, _fill_pictures)
