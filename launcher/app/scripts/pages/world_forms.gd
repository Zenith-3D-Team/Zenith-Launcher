extends RefCounted
## The Worlds page's dialogs: a new world, a server's address, the backups, renaming and deleting.

const InPlace := preload("res://scripts/core/in_place.gd")
const NetAddress := preload("res://scripts/core/net_address.gd")
const Bin := preload("res://scripts/core/bin.gd")
const Saves := preload("res://scripts/core/saves.gd")
const Installs := preload("res://scripts/core/installs.gd")
const Worlds := preload("res://scripts/core/worlds.gd")
const Ui := preload("res://scripts/ui/ui.gd")
const ModList := preload("res://scripts/core/mod_list.gd")
const Picker := preload("res://scripts/ui/picker.gd")

const KEEP := [0, 3, 5, 10, 20]  # backups of each save

var app: Control
var page: Control
var _looking := false  # which worlds the backups are of
var _reading := false  # which mods a world has


func _init(p: Control) -> void:
	page = p
	app = p.app


func new_world() -> void:
	if (app.installs.current() as Dictionary).is_empty():
		page.call("_play", "")
		return
	if _is_busy():
		return
	if app.game.knows(InPlace.NEW_WORLD_FILE):
		page.call("open_form")
		return
	var name := field("New world", "", "Name")
	var preset := 0
	var seed_text := ""
	var why := ""
	while true:
		var presets := OptionButton.new()
		for p: Array in app.game.PRESETS:
			presets.add_item(str(p[0]))
		presets.select(preset)
		presets.accessibility_name = "Preset"
		var seed_edit := field(seed_text, "Random", "Seed")
		var form := GridContainer.new()
		form.columns = 2
		form.add_theme_constant_override("h_separation", 14)
		form.add_theme_constant_override("v_separation", Ui.GAP)
		for r: Array in [["Name", name], ["Preset", presets], ["Seed", seed_edit]]:
			(r[1] as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
			form.add_child(Ui.label(str(r[0])))
			form.add_child(r[1])
		var help := Ui.label("Everything else is as in Factorio's preset. Zenith's own New game has every option of the map generator, and with a newer version of Zenith they are here too, with a preview and the mods.", Ui.SMALL, Ui.MUTED, true)
		var parts: Array = [form, help]
		if why != "":
			parts.append(Ui.label(why, Ui.SMALL, Ui.BAD, true))
		if not await app.ask("New world", Ui.column(parts, 12), "Create and play"):
			return
		preset = presets.selected
		seed_text = seed_edit.text
		var key := str(app.game.PRESETS[preset][1])
		why = str(app.game.new_world_problem(name.text, key, seed_text))
		if why == "":
			app.game.new_world(name.text, key, seed_text)
			return
		name = field(name.text, "", "Name")


## The mods of a save's world (core/world_mods.gd): to look at, and with a Zenith that knows them to turn on and off.
func mods(save: Dictionary) -> void:
	if _reading or _is_busy():
		return
	var world_mods := load("res://scripts/core/world_mods.gd") as GDScript
	var path := str(save["path"])
	_reading = true
	var done: Callable = page.call("busy", "Factorio reads the world's mods")
	var of: Dictionary = await world_mods.call("read", app, path)
	done.call()
	_reading = false
	if of["why"] != "":
		if of["why"] != (load("res://scripts/core/factorio_run.gd") as GDScript).get("STOPPED"):  # another page, or Zenith was started
			app.toast(of["why"], "bad")
		return
	if (page as Control).is_visible_in_tree() and not app.dialog_open():
		await show_mods(save, of)


## `of`: world_mods.gd read().
func show_mods(save: Dictionary, of: Dictionary) -> void:
	var world_mods := load("res://scripts/core/world_mods.gd") as GDScript
	var path := str(save["path"])
	var all: Dictionary = of["mods"]
	var missing: Dictionary = of["missing"]
	var knows: bool = app.game.knows(InPlace.WORLD_MODS)
	var can := knows and missing.is_empty()
	var now: Dictionary = of["on"] if knows else of["has"]  # an older Zenith doesn't do what waits
	var words := "These mods run with this world only. A change is made the next time you play this save; Factorio's own list stays as it is."
	if not missing.is_empty():
		words = "Missing: %s. Nothing can be changed until %s there. Factorio's Mods window gets mods; the launcher doesn't." % [ModList.names(missing.keys(), all), "it is" if missing.size() == 1 else "they are"]
	elif not can:
		words = "This is what the world has. To change it, choose a newer version of Zenith under Versions."
	var list: Control = (load("res://scripts/ui/mod_switches.gd") as GDScript).new()
	if knows and of["on"] != of["has"]:
		words += " You changed them already: that happens at the next start."
	list.call("fill", all, now, missing, not can)
	var parts := Ui.scroll_list(6)
	parts[1].add_child(list)
	(parts[0] as Control).custom_minimum_size.y = 300
	var why := Ui.label("", Ui.SMALL, Ui.BAD, true)
	why.visible = false
	var content := Ui.column([Ui.label(words, Ui.BODY, Ui.TEXT if missing.is_empty() else Ui.WARN, true), Ui.panel("deep", parts[0]), why], 12)
	content.custom_minimum_size.x = 600
	if not can:
		await app.ask("Mods of %s" % save["title"], content, "Close", "normal", "")
		return
	var was: Dictionary = ModList.troubles(of["on"], all)
	var say := func() -> void:
		# What was wrong before isn't the player's to mend here: the world runs with it.
		var bad := ModList.troubles(list.get("on"), all)
		for name: String in was:
			bad.erase(name)
		why.visible = not bad.is_empty()
		why.text = "" if bad.is_empty() else "%s %s." % [ModList.title(str(bad.keys()[0]), all), bad.values()[0]]
	list.connect("changed", say)
	if not await app.ask("Mods of %s" % save["title"], content, "Save", "go"):
		return
	var want: Dictionary = (list.get("on") as Dictionary).duplicate()
	if want == of["on"]:
		return
	if why.text != "":
		app.toast(why.text + " Nothing was changed.", "bad")
		return
	var change: Dictionary = world_mods.call("difference", of["has"], want)
	var off := change.keys().filter(func(n: String) -> bool: return not change[n])
	if not off.is_empty() and not await app.confirm("Turn off %s?" % ("a mod" if off.size() == 1 else "%d mods" % off.size()),
			"%s will be off in %s. Everything %s added disappears from the world when you next play it: buildings, items, research. Turning %s on again doesn't bring that back.\n\nThe launcher makes a backup of the save first. You find it under Backups." % [
			ModList.names(off, all, 12), save["title"], "it" if off.size() == 1 else "they", "it" if off.size() == 1 else "them"] + _what_goes(off), "Back up and turn off", "danger"):
		return
	if bool(page.call("_is_other", save)):
		return
	page.call("_once", "Saving", Callable(world_mods, "save").bind(app, path, of, want), "A backup was made. The mods change the next time you play this save." if not change.is_empty() else "The world keeps the mods it has.")


## What of Factorio's own mods a player may not think of.
static func _what_goes(off: Array) -> String:
	const GO := {"space-age": "Without Space Age all planets but Nauvis disappear, and all space platforms, with everything on them.",
		"quality": "Without Quality nothing keeps its quality.", "elevated-rails": "Without Elevated Rails all raised rails and ramps disappear.",
		"recycler": "Without Recycler all recyclers disappear."}
	var out := ""
	for name: String in GO:
		if off.has(name):
			out += "\n\n" + GO[name]
	return out


func _is_busy() -> bool:
	if app.game.running():
		app.toast(app.game.RUNNING, "warn")
	return app.game.running() or app.game.preparing


## For a server somebody runs with Zenith's relay beside it. A friend's game hosted from Zenith is Factorio's to join, so
## the form says so and leads to the guide.
func join() -> void:
	if (app.installs.current() as Dictionary).is_empty():
		page.call("_play", "")
		return
	if _is_busy():
		return
	var last := str(app.zenith.get_value("factorio", "last_address", ""))
	var why := ""
	while true:
		var edit := field(last, "192.168.1.20:34200", "Address")
		var to_guide: Array[bool] = []
		var guide := Ui.button("How to play with friends", func() -> void:
			to_guide.append(true)
			app.close_dialog())
		guide.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var parts: Array = [Ui.label("For a Factorio server on another computer that runs Zenith's relay. Write that computer's address.", Ui.BODY, Ui.TEXT, true),
			Ui.label(NetAddress.WORKS, Ui.BODY, Ui.TEXT, true), edit]
		if why != "":
			parts.append(Ui.label(why, Ui.SMALL, Ui.BAD, true))
		parts.append(Ui.row([Ui.label(app.game.FRIEND, Ui.BODY, Ui.CAPTION, true), guide], 12))
		var yes: bool = await app.ask("Connect to address", Ui.column(parts, 12), "Connect")
		if not to_guide.is_empty():
			app.open_page("guide", {"id": "launcher", "anchor": "play-with-friends"})
		if not yes:
			return
		last = edit.text
		why = str(app.game.address_problem(last))
		if why != "":
			continue
		var host: String = app.game.parse_address(last).get_slice(":", 0)
		var ip: String = await NetAddress.look_up_waiting(app.get_tree(), host)
		if ip == "" or ip.contains(":"):
			why = "Can't find %s. Is the name right, and that computer on?" % host
			continue
		if NetAddress.kind(ip) != "public":
			app.game.join(last, ip)
		elif await ask_public(host, ip):
			app.game.join(last, ip, ip)
		return


## A public address is asked about each time, whatever was agreed to before: the way there isn't encrypted.
func ask_public(host: String, ip: String) -> bool:
	var tick := CheckBox.new()
	tick.name = "Understood"
	tick.text = NetAddress.UNDERSTOOD
	var content := Ui.column([Ui.label(NetAddress.WARNING % (host if host == ip else "%s (%s)" % [host, ip]), Ui.BODY, Ui.TEXT, true),
		Ui.label(NetAddress.INSTEAD, Ui.BODY, Ui.TEXT, true), tick], 12)
	content.set_meta("tick", tick)
	return await app.ask(NetAddress.WARNING_TITLE, content, "Connect", "danger")


## The backups of this save first, then every other one: also those of saves that were renamed or deleted. {}: all of them.
func show_backups(save: Dictionary) -> void:
	if _looking:
		return
	var path := str(save.get("path", ""))
	var all: Array = app.saves.backups()
	var own: Array = app.saves.backups(path) if path != "" else []
	var rest := all.filter(func(b: Dictionary) -> bool: return not own.has(b))
	_looking = true
	await _name_worlds(own + rest)
	_looking = false
	var picked: Array[String] = []
	var away: Array[Dictionary] = []
	var limit: Array[int] = []
	var parts := Ui.scroll_list(6)
	var list: VBoxContainer = parts[1]
	for group: Array in [["Of this save", own, false], ["Of other saves", rest, true]]:
		if (group[1] as Array).is_empty():
			continue
		if path != "":
			list.add_child(Ui.heading(str(group[0]), Ui.BODY))
		for b: Dictionary in group[1]:
			list.add_child(_backup_row(b, bool(group[2]), picked, away))
	var words := "A backup comes back as a save of its own. The saves you have stay as they are."
	if all.is_empty():
		words = "There are no backups yet. Back up puts a copy of a save here."
	var room: Control = parts[0]
	var ground := Ui.panel("deep", room)
	ground.visible = not all.is_empty()
	list.minimum_size_changed.connect(func() -> void: room.custom_minimum_size.y = minf(list.get_combined_minimum_size().y, 300.0))
	var folder := Ui.button("Open folder", _open_backups)
	folder.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var keep := OptionButton.new()
	keep.accessibility_name = "How many backups of each save are kept"
	keep.tooltip_text = "Older ones go to the recycle bin after a new backup, and when Zenith closes"
	for n: int in KEEP:
		keep.add_item("Keep every backup" if n == 0 else "Keep the newest %d of each save" % n, n)
		if n == app.saves.keep_backups():
			keep.select(keep.item_count - 1)
	keep.item_selected.connect(func(i: int) -> void:
		limit.append(keep.get_item_id(i))
		app.close_dialog())
	if not all.is_empty():
		var size := 0
		for b: Dictionary in all:
			size += int(b["size"])
		words += " All of them together take %s." % Ui.size_text(size)
	var content := Ui.column([Ui.label(words, Ui.BODY, Ui.TEXT, true), ground, Ui.row([folder, Ui.spacer(), keep])], 12)
	content.custom_minimum_size.x = 640  # room for a save's name beside the buttons
	await app.ask("Backups of %s" % save["title"] if path != "" else "Backups", content, "Close", "normal", "")
	if not away.is_empty() or not limit.is_empty():
		if not away.is_empty():
			await _remove_backup(away[0])
		else:
			await _limit_backups(limit[0])
		show_backups(save)
		return
	if picked.is_empty():
		return
	var done := page.busy("Copying") as Callable
	var made := str(await app.saves.restore(picked[0]))
	done.call()
	if made == "":
		app.toast(str(app.saves.error), "bad")
		return
	app.toast("%s is among your saves." % made.get_file().get_basename(), "good")
	page.call("_show_save", made)


## "Autosave 1 of First steps": the backup itself says which world it is of (worlds.gd), and the page's list what that world
## is called. Where either doesn't, it stays "Autosave 1".
func _name_worlds(backups: Array) -> void:
	var some := backups.filter(func(b: Dictionary) -> bool: return Saves.is_autosave_name(str(b["name"])))
	if some.is_empty():
		return
	var called := {}
	for w: Dictionary in Worlds.group(page.get("_all")):
		var one: Dictionary = w["saves"][0]
		if str(one["mark"]) != "" and (w["saves"] as Array).any(func(s: Dictionary) -> bool: return Worlds._given(str(s["name"]))):
			called[one["mark"]] = str(w["title"])
	var paths := some.map(func(b: Dictionary) -> String: return str(b["path"]))
	var marks: Array = await Installs.on_worker(func() -> Array: return paths.map(func(p: String) -> String: return str(Worlds.look_into(p)[0])))
	for i in some.size():
		if called.has(marks[i]):
			some[i]["title"] = "%s of %s" % [some[i]["title"], called[marks[i]]]


func _remove_backup(backup: Dictionary) -> void:
	var firsts: Variant = Saves.first_backups()
	var first := "\n\nIt is the copy from before Zenith first wrote to this save, and Zenith doesn't make another." if firsts is Dictionary and firsts.has(str(backup["path"]).get_file()) else ""
	if await app.confirm("Remove this backup?", "The backup of %s from %s goes to the recycle bin.%s The save itself stays as it is." % [backup["title"], _in_words(int(backup["made"])), first + "\n\n" if first != "" else ""], "Remove", "danger"):
		var why := str(await app.saves.remove_backup(str(backup["path"])))
		if why == Bin.NONE:
			if not await app.confirm("Delete it for good?", "This backup can't go to a recycle bin: its drive has none, or it doesn't fit in it. It is still there. If you delete it now, it can't be brought back.%s" % first, "Delete for good", "danger"):
				return
			why = str(await app.saves.remove_backup(str(backup["path"]), true))
		page.call("_tell", why, "Removed.")


func _limit_backups(limit: int) -> void:
	var over: Array = await app.saves.over_limit(limit)
	if not over.is_empty() and not await app.confirm("Keep the newest %d of each save?" % limit, "%d older backup%s to the recycle bin now, and later ones after each new backup and when Zenith closes. The copy from before Zenith first wrote to a save always stays, and where there is no recycle bin all of them do." % [over.size(), " goes" if over.size() == 1 else "s go"], "Keep %d" % limit, "danger"):
		return
	app.saves.set_keep_backups(limit)
	var gone: int = await app.saves.thin_backups()
	if app.saves.no_bin:
		app.toast("Older backups stay: there is no recycle bin for them, and the launcher deletes none for good by itself. Remove them one by one.", "warn")
		return
	app.toast("Every backup is kept." if limit == 0 else "The newest %d of each save are kept.%s" % [limit, " %d went to the recycle bin." % gone if gone > 0 else ""], "good")


func _backup_row(backup: Dictionary, named: bool, picked: Array[String], away: Array[Dictionary]) -> Control:
	var when := Ui.when_text(int(backup["made"]))
	var facts := Ui.label("%s, %s" % [when, Ui.size_text(int(backup["size"]))], Ui.SMALL if named else Ui.BODY, Ui.MUTED if named else Ui.TEXT)
	var text := Ui.column([facts], 0)
	if named:
		var name := Ui.title(str(backup["title"]))
		name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		text.add_child(name)
		text.move_child(name, 0)
	var back := Ui.button("Restore as a new save", func() -> void:
		picked.append(str(backup["path"]))
		app.close_dialog())
	back.accessibility_name = "Restore %s of %s as a new save" % [str(backup["title"]), when]
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var off := Ui.button("Remove", func() -> void:
		away.append(backup)
		app.close_dialog(), "normal", "Puts this backup in the recycle bin")
	off.accessibility_name = "Remove the backup of %s from %s" % [str(backup["title"]), when]
	for c: Control in [text, back, off]:
		c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return Ui.panel("card", Ui.row([text, back, off], 8))


func _open_backups() -> void:
	var dir := str(app.saves.backups_dir())
	DirAccess.make_dir_recursive_absolute(dir)
	OS.shell_open(dir)


## `others`: how many more saves its world has.
func delete(save: Dictionary, others: int) -> void:
	var stay := "" if others == 0 else " The other save of this world stays." if others == 1 else " The other %d saves of this world stay." % others
	var first := InPlace.waits(app, str(save["path"]))
	var where := " (%s)" % app.worlds.place(save) if save.get("moved", false) else ""
	if Saves.Moved.original(str(save["path"])) != "":
		stay += " The file from before Zenith moved this world stays in the folder %s." % Saves.Moved.KEPT
	if await app.confirm("Delete %s?" % save["title"], (first + "\n\n" if first != "" else "") + "This one save%s, from %s, goes to the recycle bin.%s %s" % [where, _in_words(int(save["modified"])), stay, Ui.BIN_NOTE], "Delete", "danger") and not bool(page.call("_is_other", save)):
		page.call("_tell", app.saves.trash(str(save["path"])), "Removed.")


static func _in_words(when: int) -> String:
	return Ui.when_text(when, true).replace("Today", "today").replace("Yesterday", "yesterday")


func rename(save: Dictionary) -> void:
	var path := str(save["path"])
	var edit := field(path.get_file().get_basename(), "", "New name")
	var problem := Ui.label("", Ui.SMALL, Ui.BAD, true)
	while await app.ask("Rename %s" % save["title"], Ui.column([edit, problem]), "Rename"):
		var name := edit.text
		if bool(page.call("_is_other", save)):
			return
		var to := path.get_base_dir().path_join(Saves.clean_name(name) + ".zip")
		page.set("_want", to)
		app.worlds.renamed(path, to)
		var why := str(app.saves.rename(path, name))
		if why == "":
			return
		page.set("_want", "")
		edit = field(name, "", "New name")
		problem = Ui.label(why, Ui.SMALL, Ui.BAD, true)


## The folders the player added, to add one or take one off the list. Chosen in the system's own window.
func folders() -> void:
	var why := ""
	while true:
		var all: Array = app.saves.folders()
		var off: Array[String] = []
		var parts: Array = [Ui.label("Zenith's and Factorio's own folders are always in the list. Add others here, for instance one with backups or a friend's saves. The launcher only reads them, and Zenith plays a copy of a save in there.", Ui.BODY, Ui.TEXT, true)]
		for dir: String in all:
			var name := Ui.label(dir, Ui.BODY, Ui.TEXT, true)
			name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART  # within a word only where that is too long for a line
			name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var words := Ui.column([name], 0)
			words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			if not DirAccess.dir_exists_absolute(dir):
				words.add_child(Ui.label("Not there at the moment", Ui.SMALL, Ui.WARN))
			var away := Ui.button("Take off", func() -> void:
				off.append(dir)
				app.close_dialog(), "normal", "The folder and its saves stay as they are")
			away.accessibility_name = "Take %s off the list" % dir
			away.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			parts.append(Ui.panel("card", Ui.row([words, away], 12)))
		if why != "":
			parts.append(Ui.label(why, Ui.SMALL, Ui.BAD, true))
		why = ""
		var more: bool = await app.ask("Save folders", Ui.column(parts, 10), "Add a folder", "go", "Close")
		if not off.is_empty():
			app.saves.forget_folder(off[0])
			continue
		if more:
			Picker.pick(page, "Choose a folder with Factorio saves", "", add_folder)
		return


func add_folder(path: String) -> void:
	var why := str(app.saves.add_folder(path))
	if why != "":
		app.toast(why, "bad")
		return
	app.toast("Added. Its saves are under Custom.", "good")
	page.call("_set_filter", "custom")


## `label`: what a screen reader says.
static func field(text: String, placeholder: String, label: String) -> LineEdit:
	var e := LineEdit.new()
	e.text = text
	e.placeholder_text = placeholder
	e.accessibility_name = label
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return e
