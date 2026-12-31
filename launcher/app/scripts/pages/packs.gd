extends "res://scripts/ui/page.gd"
## Model packs: the installed ones in their order with their switches, those the community offers and the models for
## Factorio's mods (ui/shelf.gd).

const Motion := preload("res://scripts/ui/motion.gd")
const Shelf := preload("res://scripts/ui/shelf.gd")
const Packs := preload("res://scripts/core/packs.gd")
const Pictures := preload("res://scripts/ui/pack_pictures.gd")
const Work := preload("res://scripts/core/work.gd")
## The model viewer: loaded, with everything it needs, when it is first opened.
const VIEWER := "res://scripts/pages/model_viewer.gd"
const PICTURE := 56.0
const NAME := 175.0  # px of a pack's name that there is always room for
const ROOMY := 850.0  # px of the page: with less, a pack's Up and Down go under its View models

var _tabs: HBoxContainer
var _new: Panel  # the dot beside the Mods tab
var _installed: Control
var _list: VBoxContainer
var _pictures := Pictures.new()
var _places := {}  # pack id -> the TextureRect of its picture
var _shelf: Shelf
var _mods: Shelf = null  # made when it is first opened
var _tab := 0
var _due := false
var _narrow := false  # as the cards are now
var _viewer: Control = null
var _asked := 0  # for a viewer
var _mods_open := {"used": false, "rest": false}  # the lists' "Mods" rows: closed until pressed
var _focus_on := ""  # the pack whose "View models" gets the keyboard once the list is there again


func build() -> void:
	title = "Model packs"
	subtitle = "How things look: models only, never programs."
	add_theme_constant_override("separation", 10)
	_tabs = Shelf.tabs(["Installed", "Community", "Mods"], open_tab)
	_new = Ui.dot()
	_new.visible = false
	_tabs.add_child(_new)  # after the last tab, Mods
	add_child(_tabs)
	if app.get("config") != null:
		app.config.changed.connect(func(section: String, _key: String) -> void:
			if section == "packs":
				refresh())
	var s := Ui.page_list()
	_installed = s[0]
	_list = s[1]
	add_child(_installed)
	resized.connect(func() -> void:
		if _narrow != (size.x < ROOMY):
			refresh())
	_pictures.app = app
	_pictures.came.connect(_on_picture)
	add_child(_pictures)
	_shelf = Shelf.new()
	_shelf.visible = false
	add_child(_shelf)
	_shelf.start(app, "pack", app.packs)
	for part: Object in [app.packs, app.get("addons"), app.catalog, app.installs, app.game]:  # (an add-on's switch shows or hides its packs)
		if part != null and part.has_signal("changed"):
			part.connect("changed", refresh)


func header_actions() -> Array[Control]:
	var out: Array[Control] = [Ui.button("Open folder", _on_folder, "normal", "The models folder of the version you play: put a zip here to add it by hand")]
	if Shelf.SUBMITTING != "":
		out.push_front(Ui.button("Send in your pack", func() -> void: OS.shell_open(Shelf.SUBMITTING), "normal", "How to send in a pack you made (opens your browser)"))
	return out


## args: {tab: "community" or "mods", entry: <id>, all: true for the whole list of mods} or {models: <pack id>, on: <tab>, key: <name>} for the viewer
func shown(args: Dictionary = {}) -> void:
	if args.has("models"):
		open_viewer(str(args["models"]), {"tab": str(args.get("on", "")), "key": str(args.get("key", ""))})
		return
	if not args.is_empty():
		close_viewer()
	elif _viewer != null:
		_viewer.call("read_again")
	if args.has("tab") or args.has("entry"):
		open_tab(2 if str(args.get("tab", "")) == "mods" else 1)
		if args.has("entry"):
			(_mods if _tab == 2 else _shelf).show_entry(str(args["entry"]))
		elif args.has("all") and _tab == 2:
			_mods.show_all()
	refresh()
	_shelf.refresh()
	if _mods != null:
		_mods.refresh()
	if app.catalog != null:
		app.catalog.refresh(false)


func open_tab(i: int) -> void:
	(_tabs.get_child(i) as Button).button_pressed = true
	close_viewer()
	_tab = i
	if i == 2 and _mods == null:
		_mods = Shelf.new()
		add_child(_mods)
		_mods.start(app, "mod", app.packs)
	_show_tab()
	if i == 0:
		refresh()
	else:
		(_shelf if i == 1 else _mods).refresh()


func _show_tab() -> void:
	_installed.visible = _tab == 0
	_shelf.visible = _tab == 1
	if _mods != null:
		_mods.visible = _tab == 2


## The model viewer in the page's place, on a pack's models. Its scripts are read on a worker the first time.
func open_viewer(id: String, args := {}) -> void:
	_asked += 1
	var mine := _asked
	if not ResourceLoader.has_cached(VIEWER):
		var done := busy("Opening the models")
		await Work.script(VIEWER)
		done.call()
		if mine != _asked:
			return
	close_viewer()
	_tabs.visible = false
	for c: Control in [_installed, _shelf, _mods]:
		if c != null:
			c.visible = false
	_viewer = (load(VIEWER) as GDScript).new()
	add_child(_viewer)
	_viewer.connect("closed", close_viewer)
	_viewer.call("start", app, id, args)
	var first := _viewer.find_next_valid_focus()
	if first != null and _viewer.is_ancestor_of(first):
		first.grab_focus(true)


func close_viewer() -> void:
	_asked += 1
	if _viewer == null:
		return
	var has := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if has != null and _viewer.is_ancestor_of(has):
		has.release_focus()
		_focus_on = str(_viewer.get("pack"))
	_viewer.queue_free()
	_viewer = null
	_tabs.visible = true
	_show_tab()
	refresh()
	if _tab > 0:
		(_shelf if _tab == 1 else _mods).refresh()


func _on_folder() -> void:
	var dir: String = app.packs.folder()
	if dir == "":
		app.toast("Install Zenith first: the models folder is in its folder.", "warn")
		return
	DirAccess.make_dir_recursive_absolute(dir)
	OS.shell_open(dir)


## Once at the end of the frame, however often it is asked.
func refresh() -> void:
	if not _due:
		_due = true
		_refresh.call_deferred()


func _refresh() -> void:
	_due = false
	(_tabs.get_child(1) as Button).text = _shelf.tab_name()
	_new.visible = app.catalog != null and bool(app.catalog.mods_to_see())
	(_tabs.get_child(2) as Button).accessibility_description = "There are models for mods to look at" if _new.visible else ""
	if not _installed.is_visible_in_tree():
		return
	var were := {}
	for c: Control in _list.get_children():
		if c.has_meta("pack"):
			were[c.get_meta("pack")] = [c.get_index(), c.global_position]
	Shelf.refill(_list, _fill)
	if _focus_on != "":
		for b in _list.find_children("*", "Button", true, false):
			if str(b.get_meta("focus_key", "")) == _focus_on + "/view" and get_viewport().gui_get_focus_owner() == null:
				(b as Control).grab_focus(true)
		_focus_on = ""
	_list.sort_children.connect(_glide.bind(were), CONNECT_ONE_SHOT)  # once the list has put them in their places


## `were`: a pack's id -> [the place of its card in the list, where that was on the screen].
func _glide(were: Dictionary) -> void:
	for c: Control in _list.get_children():
		if c.has_meta("pack") and were.has(c.get_meta("pack")) and int(were[c.get_meta("pack")][0]) != c.get_index():
			Motion.fly(c, were[c.get_meta("pack")][1])


func _fill() -> void:
	Ui.clear(_list)
	_places.clear()
	_narrow = size.x < ROOMY
	var all: Array = app.packs.list() if app.packs != null else []
	if all.is_empty():
		_list.add_child(Ui.empty("Zenith isn't installed yet, so there are no packs to order.", "packs"))
		var go := Ui.button("Open Versions", func() -> void: app.open_page("versions"), "go")
		go.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_list.add_child(go)
		return
	if app.zenith.locked:
		_list.add_child(Ui.note("Zenith is running. Close it to change packs here, or use its own Model packs window."))
	var used := all.filter(Packs.in_use)
	var rest := all.filter(func(p: Dictionary) -> bool: return not Packs.in_use(p))
	_list.add_child(_group("Selected", "When two packs have a model for the same thing, the top one wins."))
	if used.is_empty():
		_list.add_child(Ui.label("No pack is in use.", Ui.BODY, Ui.MUTED))
	_rows(used, "used")
	_list.add_child(_group("Available", "Not in use. One you switch on goes to the top."))
	if rest.is_empty():
		_list.add_child(Ui.label("Every pack is in use.", Ui.BODY, Ui.MUTED))
	_rows(rest, "rest")
	var waiting: Array = app.packs.waiting()
	if not waiting.is_empty():
		_list.add_child(Ui.label("Not listed: %s. Packs that go with an add-on's look are here while that add-on is on." % ", ".join(PackedStringArray(waiting)),
			Ui.SMALL, Ui.MUTED, true))
	_pictures.want(all)


## A list's cards, each pack at its own place in the order. The packs for Factorio's mods are under one "Mods" button,
## where the first of them is; closed, Up and Down step over them all.
func _rows(packs: Array, list: String) -> void:
	var used := list == "used"
	var open: bool = _mods_open[list]
	var mods := packs.filter(func(p: Dictionary) -> bool: return bool(p["for_mods"])).size()
	var steps: Array = []  # what Up and Down move among
	for p: Dictionary in packs:
		if open or not bool(p["for_mods"]):
			steps.append(str(p["id"]))
		elif not steps.has(""):
			steps.append("")
	var headed := false
	for p: Dictionary in packs:
		var mod := bool(p["for_mods"])
		if mod and not headed:
			headed = true
			var b := Ui.button("%s Mods (%d)" % ["\u25bc" if open else "\u25b6", mods], func() -> void:
				_mods_open[list] = not open
				refresh(), "normal", "Packs for Factorio's mods. Opened, each is at its own place in the order.")
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			_list.add_child(Shelf.name_control(b, "mods-" + list))
		if not mod or open:
			_list.add_child(_row(p, steps.find(str(p["id"])) if used else -1, steps.size() if used else 0, packs.find(p) + 1))


func _group(heading: String, line: String) -> Control:
	var words := Ui.label(line, Ui.SMALL, Ui.MUTED, true)
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return Ui.row([Ui.heading(heading), words], 12)


func _on_picture(id: String) -> void:
	if _places.has(id):
		(_places[id] as TextureRect).texture = _pictures.of(id)
		(_places[id].get_meta("none") as Control).visible = _pictures.of(id) == null


## A pack's own picture, let into its card; a small box until it is there, or when the pack has none.
func _picture(id: String, used: bool) -> Control:
	var t := TextureRect.new()
	t.custom_minimum_size = Vector2(PICTURE, PICTURE)
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var none := Ui.icon("packs", 26, Ui.MUTED)
	none.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	t.set_meta("none", none)
	var place := Ui.panel("deep", t)
	place.add_theme_stylebox_override("panel", Ui.box("deep", 3, 3))
	place.add_child(none)
	place.mouse_filter = Control.MOUSE_FILTER_IGNORE
	place.modulate.a = 1.0 if used else 0.6
	_places[id] = t
	_on_picture(id)
	return place


## `at`: its row among the `of` that Up and Down move among, -1 when it isn't in use. `number`: its place in the order.
func _row(p: Dictionary, at: int, of: int, number := 0) -> Control:
	var id := str(p["id"])
	var used := at >= 0
	var broken := str(p["problem"]) != ""
	var on := CheckButton.new()
	on.set_pressed_no_signal(used)
	on.disabled = app.zenith.locked or broken
	on.tooltip_text = "Zenith can't use this pack" if broken else "Switch %s %s" % [str(p["name"]), "off" if used else "on"]
	on.accessibility_name = str(p["name"])
	on.toggled.connect(func(to: bool) -> void:
		Shelf.say(app, app.packs.set_used(id, to), "")
		refresh())
	Shelf.name_control(on, id + "/on")
	var kind: String = {"builtin": "part of Zenith", "loose": "single files", "folder": "a folder", "zip": "a zip",
		"addon": "from the add-on %s" % str(p.get("addon", ""))}.get(str(p["kind"]), "")
	if str(p["kind"]) == "zip" and not bool(p["removable"]):
		kind = "came with Zenith"
	var head := LinkButton.new()
	head.text = str(p["name"])
	head.tooltip_text = "View the models of " + str(p["name"])
	head.underline = LinkButton.UNDERLINE_MODE_ON_HOVER
	head.add_theme_font_override("font", Ui.bold())
	head.add_theme_font_size_override("font_size", Ui.LEAD)
	head.add_theme_color_override("font_color", Ui.CAPTION if used else Ui.MUTED)
	head.pressed.connect(open_viewer.bind(id))
	if Ui.bold().get_string_size(head.text, HORIZONTAL_ALIGNMENT_LEFT, -1, Ui.LEAD).x > NAME:  # it gets what room there is
		head.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		head.custom_minimum_size.x = NAME
		head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	Shelf.name_control(head, id + "/name")
	var top := HFlowContainer.new()  # the link goes under the name where there is no room beside it
	top.add_theme_constant_override("h_separation", 10)
	top.add_theme_constant_override("v_separation", 0)
	top.add_child(head)
	var link := str(p["homepage"])
	if link != "":
		var site := LinkButton.new()
		site.text = Packs.link_name(link)
		site.tooltip_text = link
		site.add_theme_color_override("font_color", Ui.LINK)
		site.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		site.pressed.connect(func() -> void: OS.shell_open(link))
		top.add_child(Shelf.name_control(site, id + "/site"))
	var text := Ui.column([top, Shelf.facts(["Version " + str(p["version"]) if str(p["version"]) != "" else "",
		"by " + str(p["author"]) if str(p["author"]) != "" else "", str(p["licence"]), kind])], 2)
	if str(p["description"]) != "":
		var d := Ui.label(str(p["description"]), Ui.BODY, Ui.TEXT, true)
		d.max_lines_visible = 2
		d.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		d.tooltip_text = str(p["description"])
		d.mouse_filter = Control.MOUSE_FILTER_PASS
		text.add_child(d)
	if str(p["look"]) != "" or id in app.packs.DEFAULT_OFF:
		text.add_child(Ui.label("Goes with an add-on's look: Zenith switches it on and off with that look.", Ui.SMALL, Ui.MUTED, true))
	if str(p["problem"]) != "":
		text.add_child(Ui.label("Zenith can't use it: %s." % str(p["problem"]), Ui.BODY, Ui.BAD, true))
	var place := Ui.label(str(number if number > 0 else at + 1) if used else "", Ui.LEAD, Ui.MUTED)
	place.custom_minimum_size.x = 18
	place.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var picture := _picture(id, used)
	var row := Ui.row([place, on, picture, text], 11)
	var buttons := Ui.row([], 6)
	var more := Ui.row([], 6)  # under them: the same button is at the same place on every card
	more.alignment = BoxContainer.ALIGNMENT_END
	var update: Dictionary = p["update"]
	if not update.is_empty():
		var u := Ui.button("Update", _on_update.bind(update), "go", "To version %s, %s" % [str(update["latest"]["version"]), Ui.size_text(int(update["latest"]["size"]))])
		u.disabled = app.zenith.locked or app.packs.busy(str(update["id"]))
		more.add_child(Shelf.name_control(u, id + "/update"))
	if bool(p["removable"]):
		var r := Ui.button("Uninstall", _on_remove.bind(p), "normal", "Moves it to the recycle bin; asks first")
		r.disabled = app.zenith.locked
		more.add_child(Shelf.name_control(r, id + "/remove"))
	var view := Ui.button("View models", open_viewer.bind(id), "normal", "See everything in %s, and choose what is used" % str(p["name"]))
	view.accessibility_name = "View the models of " + str(p["name"])
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_child(Shelf.name_control(view, id + "/view"))
	var right := Ui.column([buttons], 6)
	if used:
		if _narrow:
			buttons =Ui.row([], 6)
			buttons.alignment = BoxContainer.ALIGNMENT_END
			right.add_child(buttons)
		var up := Ui.button("Up", _on_move.bind(id, -1), "dark", "Move %s up" % str(p["name"]))
		up.accessibility_name = up.tooltip_text
		up.disabled = at == 0 or app.zenith.locked
		buttons.add_child(Shelf.name_control(up, id + "/up"))
		var down := Ui.button("Down", _on_move.bind(id, 1), "dark", "Move %s down" % str(p["name"]))
		down.accessibility_name = down.tooltip_text
		down.disabled = at == of - 1 or app.zenith.locked
		buttons.add_child(Shelf.name_control(down, id + "/down"))
	right.size_flags_horizontal = Control.SIZE_SHRINK_END
	if more.get_child_count() > 0:
		right.add_child(more)
	else:
		more.free()
	row.add_child(right)
	for c: Control in [place, on, picture, right]:
		c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for b: Control in buttons.get_children():
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var card := Ui.panel("card" if used else "card_off", row)
	card.set_meta("pack", id)
	return card


func _on_move(id: String, by: int) -> void:
	Shelf.say(app, app.packs.move(id, by, not bool(_mods_open["used"])), "")
	refresh()


func _on_update(entry: Dictionary) -> void:
	refresh()
	var why: String = await app.packs.install(entry)
	Shelf.say(app, why, "%s %s is installed." % [str(entry["name"]), str(entry["latest"]["version"])])
	refresh()


func _on_remove(p: Dictionary) -> void:
	if await app.confirm("Uninstall %s?" % str(p["name"]), "The pack goes to the recycle bin. %s Zenith uses the next pack that has a model." % Ui.BIN_NOTE, "Uninstall", "danger"):
		Shelf.say(app, app.packs.remove(str(p["id"])), "%s is uninstalled." % str(p["name"]))
		refresh()
