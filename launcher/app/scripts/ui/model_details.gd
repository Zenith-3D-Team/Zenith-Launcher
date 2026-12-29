extends VBoxContainer
## The right of the model viewer: what is picked in 3D or as a picture beside Factorio's own, and every pack's version of
## it with its buttons.

const Ui := preload("res://scripts/ui/ui.gd")
const Content := preload("res://scripts/core/content.gd")
const Catalog := preload("res://scripts/core/model_catalog.gd")
const Choices := preload("res://scripts/core/model_choices.gd")
const Names := preload("res://scripts/core/model_names.gd")
const Work := preload("res://scripts/core/model_work.gd")
const Pictures := preload("res://scripts/core/factorio_pictures.gd")
const Icons := preload("res://scripts/ui/model_icons.gd")
const View := preload("res://scripts/ui/model_view.gd")

const HINT := "Pick something on the left to see it, and to take it from a pack of your choice whatever the order."
const PICTURE_SIDE := 256
const CARDS_HIGH := 124
const NAME_WIDE := 150  # of a pack on its card: "Wube3DP (Adapted)" is whole

signal pictures_shown

var viewer: Control  # pages/model_viewer.gd
var view: View
var tab := ""
var key := ""
var shown := ""  # the pack whose version is seen
var variant := ""
var _several: Array = []
var _listed := ""
var _name: Label
var _variants: OptionButton
var _moving: CheckBox
var _under: Label
var _pictures: HBoxContainer
var _cards: VBoxContainer
var _asked := 0
var _seen := ""  # what the view has now


func start(v: Control) -> void:
	viewer = v
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 6)
	_name = Ui.heading("", Ui.LEAD)
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_variants = OptionButton.new()
	_variants.tooltip_text = "Its other shapes, directions and poses"
	_variants.fit_to_longest_item = false
	_variants.custom_minimum_size.x = 150
	_variants.item_selected.connect(func(i: int) -> void:
		variant = str(_variants.get_item_metadata(i))
		_show_picture(true))
	_moving = CheckBox.new()
	_moving.text = "Moving parts"
	_moving.button_pressed = true
	_moving.toggled.connect(func(on: bool) -> void: view.set_moving(on))
	add_child(Ui.row([_name, _moving, _variants], 6))
	view = View.new()
	view.app = viewer.get("app")
	view.shown_model.connect(func() -> void: _moving.visible = view.visible and view.has_moving())
	view.shown_model.connect(_prepare_beside, CONNECT_DEFERRED)
	add_child(view)
	_pictures = Ui.row([], 16)
	_pictures.alignment = BoxContainer.ALIGNMENT_CENTER
	_pictures.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_pictures)
	_under = Ui.label("", Ui.SMALL, Ui.MUTED, true)
	_under.max_lines_visible = 2
	_under.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_under.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_under)
	var s := Ui.scroll_list(4)
	(s[0] as Control).size_flags_vertical = Control.SIZE_FILL
	(s[0] as Control).custom_minimum_size.y = CARDS_HIGH
	_cards = s[1]
	add_child(s[0])
	clear()


func _choices() -> Choices:
	return viewer.get("choices")


func _catalog() -> Catalog:
	return viewer.get("catalog")


func clear() -> void:
	_asked += 1
	key = ""
	_several = []
	_seen = ""
	_name.text = ""
	_variants.visible = false
	_moving.visible = false
	_under.text = ""
	_pictures.visible = false
	view.visible = true
	view.say(HINT)
	Ui.clear(_cards)


func show_one(on: String, name: String, listed: String, wanted := "") -> void:
	if key == name and tab == on and _listed == listed and _several.is_empty() and (wanted == "" or wanted == variant):
		return
	tab = on
	key = name
	_listed = listed
	_several = []
	shown = listed
	variant = wanted
	_name.text = str(viewer.call("name_of", tab, key))
	_name.tooltip_text = key
	_name.mouse_filter = Control.MOUSE_FILTER_PASS
	_fill_variants()
	_show_picture(false)
	_fill_cards()


func show_several(on: String, names: Array, listed: String) -> void:
	tab = on
	_several = names
	_listed = listed
	_name.text = "%d picked" % names.size()
	_fill_cards()


## After a change: the cards again, and the picture when it is drawn another way.
func refresh() -> void:
	if key == "" and _several.is_empty():
		return
	_fill_cards()
	if _several.is_empty():
		_show_picture(true)
	if bool(viewer.call("is_locked")) and not view.busy:  # the game needs the memory more
		view.let_go()


# --- the picture ------------------------------------------------------------------------------------------------------

## The model names the picker offers for a family in the pack shown: its own, or those of the tier it is recoloured from.
func _models_of(fam: String) -> Array:
	var c := _catalog()
	var have: Array = c.families(shown).get(fam, [])
	if have.is_empty() and shown != Catalog.FACTORIO:
		var base := _choices().pbr_family(shown, fam)
		return Names.picker_variants(base, c.families(shown).get(base, []))
	return Names.picker_variants(fam, have)


func _names_of(name: String) -> Array:
	var c := _catalog()
	if shown != Catalog.FACTORIO:
		if tab == "models":
			return _models_of(name)
		if tab == "items":
			return c.names.variants_in(c.pack(shown)["items"], name)
	return []


static func _first_of(name: String, names: Array) -> String:
	return name if names.has(name) or names.is_empty() else str(names[0])


func _fill_variants() -> void:
	_variants.clear()
	var c := _catalog()
	var names := _names_of(key)
	if not names.has(variant):
		variant = _first_of(key, names)
	var fam := c.names.family(str(names[0])) if tab == "models" and not names.is_empty() else key
	for i in names.size():
		_variants.add_item(Names.variant_label(fam, str(names[i])) if tab == "models" else ("Variant %d" % (i + 1)))
		_variants.set_item_metadata(i, names[i])
		if str(names[i]) == variant:
			_variants.select(i)
	_variants.visible = names.size() > 1


func _show_picture(keep_angle: bool) -> void:
	var work := Work.of(_catalog(), _choices(), shown, tab, key, variant)
	if str(work["id"]) == _seen:
		return
	_seen = work["id"]
	var flat := bool(work["flat"])
	view.visible = not flat
	_pictures.visible = flat
	if flat:
		_moving.visible = false
		view.say("")
		_show_flat()
	else:
		_say_credit()
		view.show_from(work["load"], keep_angle, _id_of(work))


## The packs are read anew when one of them changes, and what was kept of the old ones isn't used again.
func _id_of(work: Dictionary) -> String:
	return "%d|%s" % [_catalog().get_instance_id(), str(work["id"])]


## The rows next to the one that is shown are most likely picked next.
func _prepare_beside() -> void:
	if key == "" or shown != _listed or not view.visible or bool(viewer.call("is_locked")):
		return
	var list: Array = []
	for name: String in viewer.call("beside", key):
		var names := _names_of(name)
		var work := Work.of(_catalog(), _choices(), shown, tab, name, _first_of(name, names))
		if not bool(work["flat"]):
			list.append([_id_of(work), work["load"]])
	view.prepare(list)


func _say_credit() -> void:
	var p: Dictionary = viewer.call("pack_info", shown)
	_under.text = "%s. It can look a little different in Zenith. Drag to turn, wheel to zoom." % credit_line(p, str((_catalog().pack(shown)["info"] as Dictionary).get("credit", "")))
	_under.tooltip_text = _under.text


## Who made it, in one line (model_packs_window.gd credit_line).
static func credit_line(p: Dictionary, credit: String) -> String:
	if credit != "":
		return credit
	var author := str(p.get("author", ""))
	var licence := str(p.get("licence", ""))
	if licence.begins_with("\u00a9"):
		return licence.get_slice(",", 0).get_slice(";", 0) if author == "" \
			else "\u00a9 " + author + (" \u00b7 used with permission" if licence.to_lower().contains("permission") else "")
	var bits := PackedStringArray([author] if author != "" else [])
	if licence != "" and licence.length() <= 32:
		bits.append(licence)
	return " \u00b7 ".join(bits) if not bits.is_empty() else str(p.get("name", ""))


## A pack's picture and Factorio's own side by side.
func _show_flat() -> void:
	_asked += 1
	var mine := _asked
	Ui.clear(_pictures)
	var c := _catalog()
	_under.text = ""
	if shown == Catalog.FACTORIO and tab in ["models", "items"]:
		_under.text = "Zenith stands Factorio's own picture up in the world. The launcher shows its icon instead."
	elif tab == "decor" and shown != Catalog.FACTORIO and c.files_of(shown, tab, key).is_empty():
		_under.text = "This pack leaves it out of the world."
	elif tab == "tiles" and not _choices().tiles_on:
		_under.text = "Ground textures from packs are off in Zenith's graphics settings."
	_under.tooltip_text = _under.text
	var asked: Array = [[shown, str(viewer.call("pack_name", shown))]]
	if shown != Catalog.FACTORIO:
		asked.append([Catalog.FACTORIO, "Factorio's own"])
	for a: Array in asked:
		var t := TextureRect.new()
		t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		t.size_flags_vertical = Control.SIZE_EXPAND_FILL
		t.custom_minimum_size = Vector2(120, 90)
		var words := Ui.label(str(a[1]), Ui.SMALL, Ui.MUTED)
		words.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		words.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_pictures.add_child(Ui.column([t, words], 4))
		a.append(t)
		a.append(words)
	var on := tab
	var name := key
	for a: Array in asked:
		var id := str(a[0])
		var img: Image = await Content.off_thread(viewer.get("app"), func() -> Variant: return _one_picture(c, id, on, name))
		if mine != _asked:
			return
		if img != null:
			(a[2] as TextureRect).texture = ImageTexture.create_from_image(img)
		else:
			(a[3] as Label).text = "%s: no picture" % str(a[1])
	pictures_shown.emit()


static func _one_picture(c: Catalog, id: String, on: String, name: String) -> Image:
	var img := Icons.picture(c, id, on, name, 128)
	return Pictures.fit(img, PICTURE_SIDE) if img != null else null


# --- the packs' versions ----------------------------------------------------------------------------------------------

func _fill_cards() -> void:
	Ui.clear(_cards)
	if not _several.is_empty():
		_cards.add_child(_bulk_card())
		return
	var ch := _choices()
	var used := ch.in_use(tab, key)
	var there := ch.having(tab, key)
	# The player's own choice of a pack that isn't in use is still saved: said, with the way to forget it.
	var mine := str(ch.choices.get(Choices.key_of(tab, key), ""))
	if mine != "" and not ch.is_active(mine) and not (viewer.call("pack_info", mine) as Dictionary).is_empty():
		_cards.add_child(_gone_choice(mine))
	# Packs that are off or broken are left out, but for the one being looked at.
	var listed := there.filter(func(p: Dictionary) -> bool: return ch.is_active(str(p["id"])) or str(p["id"]) in [shown, _listed])
	for p: Dictionary in listed:
		_cards.add_child(_card(p, used))
	if listed.is_empty():
		_cards.add_child(Ui.label("No pack has it." if there.is_empty() else "No pack in use has it.", Ui.BODY, Ui.MUTED))


## A line for a choice whose pack isn't in use.
func _gone_choice(id: String) -> Control:
	var p: Dictionary = viewer.call("pack_info", id)
	var why := "that pack is off" if str(p["problem"]) == "" else "Zenith can't use that pack"
	var words := Ui.label("You chose %s, but %s." % [str(p["name"]), why], Ui.SMALL, Ui.MUTED, true)
	var back := Ui.button("Use the packs' order", func() -> void: viewer.call("changed", _choices().choose(tab, key, "")), "normal", "Give it back to the packs' order")
	back.disabled = bool(viewer.call("is_locked"))
	for c: Control in [words, back]:
		c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return Ui.row([words, back], 8)


func _card(p: Dictionary, used: String) -> Control:
	var id := str(p["id"])
	var ck := Choices.key_of(tab, key)
	var ch := _choices()
	var locked := bool(viewer.call("is_locked"))
	var off := ch.is_disabled(id, ck)
	var chosen := ch.chosen(tab, key) == id
	var state := ""
	if str(p["problem"]) != "":
		state = "Zenith can't use this pack"
	elif not bool(p["on"]):
		state = "This pack is off"
	elif off:
		state = "Switched off in this pack"
	elif used == id:
		state = "In use, your choice" if chosen else "In use, first in your order"
	var head := Ui.title(str(p["name"]))
	head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	head.max_lines_visible = 2
	head.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.tooltip_text = head.text
	head.mouse_filter = Control.MOUSE_FILTER_PASS
	var text := Ui.column([head], 0)
	if state != "":
		var s := Ui.label(state, Ui.SMALL, Ui.GOOD if used == id and not off else Ui.MUTED)
		s.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		text.add_child(s)
	text.custom_minimum_size.x = NAME_WIDE
	var row := Ui.row([], 6)
	if tab in ["models", "items"] and id != Catalog.FACTORIO:
		var pbr := CheckBox.new()
		pbr.text = "PBR"
		pbr.tooltip_text = "This one's metal and gloss as its file says. Off: matt, like Factorio's pictures."
		pbr.set_pressed_no_signal(ch.model_pbr(id, key if tab == "items" else ch.pbr_family(id, key), tab == "items"))
		pbr.disabled = locked
		pbr.toggled.connect(func(on: bool) -> void: viewer.call("changed", ch.set_model_pbr(id, key, on, tab == "items")))
		row.add_child(pbr)
	var switch := CheckButton.new()
	switch.tooltip_text = "Use this pack's version when its turn comes. Off: the packs under it are asked."
	switch.set_pressed_no_signal(not off)
	switch.disabled = locked
	switch.toggled.connect(func(on: bool) -> void: viewer.call("changed", ch.set_disabled(id, tab, [key], not on)))
	row.add_child(switch)
	if id != shown:
		row.add_child(Ui.button("View", _on_view.bind(id), "dark", "See this pack's version"))
	if chosen:
		var back := Ui.button("Use the packs' order", func() -> void: viewer.call("changed", ch.choose(tab, key, "")), "normal", "Give it back to the packs' order")
		back.disabled = locked
		row.add_child(back)
	else:
		var now := used == id and not off
		var use := Ui.button("Always use this" if now else "Use this one", func() -> void: viewer.call("changed", ch.choose(tab, key, id)), "normal" if now else "go",
			"Keep taking it from this pack when the order changes" if now else "Take it from this pack whatever the order")
		use.disabled = locked or not bool(p["on"]) or str(p["problem"]) != ""
		row.add_child(use)
	for c: Control in row.get_children() + [text, row]:
		c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.size_flags_horizontal = Control.SIZE_SHRINK_END
	var both := HFlowContainer.new()  # in a small window the buttons go under the name
	both.add_theme_constant_override("h_separation", 6)
	both.add_theme_constant_override("v_separation", 2)
	both.add_child(text)
	both.add_child(row)
	var card := Ui.panel("card", both)
	card.add_theme_stylebox_override("panel", Ui.chosen("card_selected", 12, 4) if id == shown else Ui.box("card_off" if off or not bool(p["on"]) else "card", 12, 4))
	return card


func _on_view(id: String) -> void:
	shown = id
	_fill_variants()
	_show_picture(true)
	_fill_cards()


func _bulk_card() -> Control:
	var ch := _choices()
	var p: Dictionary = viewer.call("pack_info", _listed)
	var names := _several
	var locked := bool(viewer.call("is_locked"))
	var use := Ui.button("Use these", func() -> void: viewer.call("changed", ch.set_disabled(_listed, tab, names, false, true)), "go", "Take them from this pack whatever the order")
	use.disabled = locked or not ch.is_active(_listed)
	var off := Ui.button("Switch off here", func() -> void: viewer.call("changed", ch.set_disabled(_listed, tab, names, true)), "normal", "This pack's versions aren't used; the packs under it are asked")
	var on := Ui.button("Switch on here", func() -> void: viewer.call("changed", ch.set_disabled(_listed, tab, names, false)), "normal")
	var back := Ui.button("Use the packs' order", func() -> void: viewer.call("changed", ch.reset_some(_listed, tab, names)), "normal", "Your choices for them are forgotten")
	for b: Button in [off, on, back]:
		b.disabled = locked
	var flow := HFlowContainer.new()
	for b: Button in [use, off, on, back]:
		flow.add_child(b)
	return Ui.panel("card", Ui.column([Ui.label("%d picked in %s" % [names.size(), str(p.get("name", ""))], Ui.BODY, Ui.CAPTION, true), flow], 6))
