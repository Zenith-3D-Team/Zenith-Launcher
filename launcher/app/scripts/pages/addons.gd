extends "res://scripts/ui/page.gd"
## Add-ons: the installed ones with their switches, the Zenith team's and the community's (ui/shelf.gd).

const Shelf := preload("res://scripts/ui/shelf.gd")
const Paths := preload("res://scripts/core/paths.gd")
const Packs := preload("res://scripts/core/packs.gd")
const Actions := preload("res://scripts/ui/entry_actions.gd")

var _tabs: HBoxContainer
var _installed: Control
var _list: VBoxContainer
var _official: Shelf
var _shelf: Shelf  # the community's
var _due := false
var _options: Control  # pages/addon_options.gd, once Settings was pressed


func build() -> void:
	title = "Add-ons"
	subtitle = "Extras for Zenith. A new one stays off until you switch it on."
	add_theme_constant_override("separation", 10)
	_tabs = Shelf.tabs(["Installed", "Official", "Community"], open_tab)
	add_child(_tabs)
	var s := Ui.page_list()
	_installed = s[0]
	_list = s[1]
	add_child(_installed)
	_official = Shelf.new()
	_shelf = Shelf.new()
	for shelf: Shelf in [_official, _shelf]:
		shelf.visible = false
		add_child(shelf)
		shelf.start(app, "official" if shelf == _official else "addon", app.addons)
	for part: Object in [app.addons, app.catalog, app.installs, app.game]:
		if part != null and part.has_signal("changed"):
			part.connect("changed", refresh)


func header_actions() -> Array[Control]:
	return [Ui.button("Open folder", _on_folder, "normal", "Your own add-ons: put a zip here to add it by hand")]


## args: {tab: "official" or "community", entry: <id>}
func shown(args: Dictionary = {}) -> void:
	var tab := str(args.get("tab", ""))
	if args.has("entry"):
		var e: Dictionary = app.catalog.entry("addon", str(args["entry"])) if app.catalog != null else {}
		tab = "official" if Shelf.kind_of(e) == "official" else "community"
	if tab in ["official", "community"]:
		open_tab(1 if tab == "official" else 2)
		if args.has("entry"):
			(_official if tab == "official" else _shelf).show_entry(str(args["entry"]))
	refresh()
	_official.refresh()
	_shelf.refresh()
	if app.catalog != null:
		app.catalog.refresh(false)


func open_tab(i: int) -> void:
	_close_options(false)
	(_tabs.get_child(i) as Button).button_pressed = true
	_installed.visible = i == 0
	_official.visible = i == 1
	_shelf.visible = i == 2
	if i == 0:
		refresh()
	else:
		(_official if i == 1 else _shelf).refresh()


func _on_folder() -> void:
	DirAccess.make_dir_recursive_absolute(Paths.user_addons_dir())
	OS.shell_open(Paths.user_addons_dir())


## Once at the end of the frame, however often it is asked.
func refresh() -> void:
	if not _due:
		_due = true
		_refresh.call_deferred()


func _refresh() -> void:
	_due = false
	if not is_visible_in_tree():
		return
	(_tabs.get_child(2) as Button).text = _shelf.tab_name()
	if _installed.visible:
		Shelf.refill(_list, _fill)
	# The lists of settings are read beside it, on a worker: the page is there first.
	var read_now: bool = await app.addons.settings().update(self)
	if _options != null and _options.visible:
		var m: Dictionary = app.addons.item(_options.id)
		var known := _known(m)
		if known.is_empty():  # taken out meanwhile
			_close_options()
		else:
			_options.renew(known)
	elif read_now and _installed.is_visible_in_tree():
		Shelf.refill(_list, _fill)


# --- an add-on's settings ----------------------------------------------------------------------------------------------

func _open_options(m: Dictionary) -> void:
	if _options == null:
		_options = (load("res://scripts/pages/addon_options.gd") as GDScript).new(app)
		_options.connect("closed", _close_options)
		add_child(_options)
	_tabs.visible = false
	_installed.visible = false
	_options.visible = true
	_options.open(m, _known(m))


func _known(m: Dictionary) -> Dictionary:
	return app.addons.settings().of(str(m["id"]), str(m["version"])) if not m.is_empty() else {}


## Back to the list, with the keyboard where it was.
func _close_options(to_list := true) -> void:
	if _options == null or not _options.visible:
		return
	_options.visible = false
	_tabs.visible = true
	_installed.visible = to_list
	if to_list:
		Shelf.refill(_list, _fill)
		for c in _list.find_children("*", "Button", true, false):
			if str(c.get_meta("focus_key", "")) == str(_options.id) + "/settings":
				(c as Control).grab_focus()


func _fill() -> void:
	Ui.clear(_list)
	var all: Array = app.addons.list() if app.addons != null else []
	if app.zenith.locked:
		_list.add_child(Ui.note("Zenith is running. Close it to change add-ons here, or use its own Add-ons menu."))
	var look: Dictionary = app.addons.look_missing() if app.addons != null else {}
	if not look.is_empty():
		var b := Ui.button("Install " + str(look["name"]), _on_look_back.bind(look), "go")
		b.disabled = app.zenith.locked or app.addons.busy(str(look["id"]))
		_list.add_child(Ui.note("Your look is from %s, which no longer comes with Zenith." % str(look["name"]),
			Shelf.name_control(b, str(look["id"]) + "/offer")))
	if all.is_empty():
		_list.add_child(Ui.empty("No add-ons are installed.\nLook under Official, or install Zenith, which comes with several.", "addons"))
	for m: Dictionary in all:
		_list.add_child(_row(m))


func _row(m: Dictionary) -> Control:
	var id := str(m["id"])
	var broken := str(m["problem"]) != ""
	var on := CheckButton.new()
	on.set_pressed_no_signal(bool(m["on"]) and not broken)
	on.disabled = app.zenith.locked or broken
	on.tooltip_text = "Switch %s %s" % [str(m["name"]), "off" if bool(m["on"]) else "on"]
	on.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	on.toggled.connect(func(to: bool) -> void: _on_switch(m, to))
	Shelf.name_control(on, id + "/on")
	var name_label := Ui.heading(str(m["name"]), Ui.LEAD)
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if not on.button_pressed:
		name_label.add_theme_color_override("font_color", Ui.MUTED)
	var text := Ui.column([name_label, Shelf.facts(["Version " + str(m["version"]) if str(m["version"]) != "" else "",
		"by " + str(m["author"]) if str(m["author"]) != "" else "", "came with Zenith" if not bool(m["user"]) else "added by you",
		"3D models" if bool(m["models_only"]) else ""])], 2)
	if str(m["description"]) != "":
		text.add_child(Ui.label(str(m["description"]), Ui.BODY, Ui.TEXT, true))
	if not (m["for_mods"] as Array).is_empty():
		text.add_child(Ui.label(_made_for(m["for_mods"]), Ui.SMALL, Ui.MUTED, true))
	if str(m["needs"]) != "":
		text.add_child(Ui.label(str(m["needs"]), Ui.SMALL, Ui.MUTED, true))
	if broken:
		text.add_child(Ui.label("Zenith can't use it: %s." % str(m["problem"]), Ui.BODY, Ui.BAD, true))
	elif bool(m["on"]):
		for need: Dictionary in m["missing"]:
			text.add_child(_need(m, need))
	var row := Ui.row([on, text], 14)
	var known := _known(m)
	if str(m["model_pack"]) != "" and bool(m["on"]) and not broken and app.packs != null and Packs.is_recent(app):
		var pack := Packs.ADDON_PREFIX + id
		row.add_child(Shelf.name_control(Ui.button("View models", func() -> void: app.open_page("packs", {"models": pack}), "normal", "See everything in it, and choose what is used"), id + "/models"))
	if bool(m["models_only"]):
		pass  # it has no program that could have settings
	elif not known.is_empty() and not (known["settings"] as Array).is_empty() and not broken:
		row.add_child(Shelf.name_control(Ui.button("Settings", _open_options.bind(m), "normal", "What you can change about it"), id + "/settings"))
	elif known.is_empty() and app.addons.settings().ready() and not broken:
		text.add_child(Ui.label("Its settings show here once Zenith has run with it on.", Ui.SMALL, Ui.MUTED, true))
	var update: Dictionary = m["update"]
	if not update.is_empty():
		var u := Ui.button("Update", _on_update.bind(update), "go", "To version %s, %s" % [str(update["latest"]["version"]), Ui.size_text(int(update["latest"]["size"]))])
		u.disabled = app.zenith.locked or app.addons.busy(str(update["id"]))
		row.add_child(Shelf.name_control(u, id + "/update"))
	var r := Ui.button("Uninstall", _on_uninstall.bind(m), "normal", "Moves it to the recycle bin; asks first")
	r.disabled = app.zenith.locked or app.addons.busy(id)
	row.add_child(Shelf.name_control(r, id + "/uninstall"))
	var buttons := Ui.row([], 6)  # nearer to one another than to the text, as on a pack's card
	for b in row.get_children().slice(2):
		b.reparent(buttons, false)
	if buttons.get_child_count() > 0:
		buttons.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(buttons)
	else:
		buttons.free()
	return Ui.panel("card" if on.button_pressed else "card_off", row)



## Which Factorio mods an add-on is for, by the names the mods have themselves.
static func _made_for(mods: Array) -> String:
	var names := PackedStringArray(mods.slice(0, 4).map(func(n: String) -> String: return n.left(60).replace("\n", " ")))
	return "Made for the Factorio mod%s %s%s." % ["" if mods.size() == 1 else "s", ", ".join(names), " and others" if mods.size() > 4 else ""]


## A line for something a switched-on add-on needs and doesn't have, with the button that puts it right.
func _need(m: Dictionary, need: Dictionary) -> Control:
	var said := {"absent": "It needs %s, which isn't installed.", "off": "It needs %s, which is off.",
		"version": "It needs %s; you have another version.", "mod": "It needs %s in the game you play."}
	var line := Ui.label(str(said[str(need["state"])]) % str(need["text"]), Ui.BODY, Ui.CAPTION if str(need["state"]) == "mod" else Ui.WARN, true)
	var row := Ui.row([line])
	var key := "%s/need/%s" % [str(m["id"]), str(need["id"])]
	var b: Button = null
	if str(need["state"]) == "off":
		b = Ui.button("Switch on " + str(need["name"]), _on_need_on.bind(str(need["id"])))
	elif not (need["entry"] as Dictionary).is_empty():
		b = Ui.button("Install " + str(need["name"]), _on_update.bind(need["entry"]), "go")
	if b != null:
		b.disabled = app.zenith.locked
		row.add_child(Shelf.name_control(b, key))
	return row


func _on_need_on(id: String) -> void:
	var m: Dictionary = app.addons.item(id)
	if not m.is_empty():
		_on_switch(m, true)


func _on_switch(m: Dictionary, on: bool) -> void:
	if await Actions.may_switch(app, m, on):
		Shelf.say(app, app.addons.set_on(str(m["id"]), on), "")
	refresh()


func _on_update(entry: Dictionary) -> void:
	var was_there: bool = not (app.addons.item(str(entry["id"])) as Dictionary).is_empty()
	refresh()
	var why: String = await app.addons.install(entry)
	var off: bool = not was_there and not bool((app.addons.item(str(entry["id"])) as Dictionary).get("on", false))
	Shelf.say(app, why, "%s %s is installed." % [str(entry["name"]), str(entry["latest"]["version"])] + (" It is off until you switch it on." if off else ""))
	refresh()


## Installs the add-on of the look the player had and switches it on: one press puts the picture back.
func _on_look_back(entry: Dictionary) -> void:
	refresh()
	var why: String = await app.addons.install(entry)
	if why == "":
		why = app.addons.set_on(str(entry["id"]), true)
	Shelf.say(app, why, "%s is installed and on." % str(entry["name"]))
	refresh()


func _on_uninstall(m: Dictionary) -> void:
	if await app.confirm("Uninstall %s?" % str(m["name"]), Actions.uninstall_question(app, m), "Uninstall", "danger"):
		Shelf.say(app, app.addons.uninstall(str(m["id"])), "%s is uninstalled." % str(m["name"]))
		refresh()
