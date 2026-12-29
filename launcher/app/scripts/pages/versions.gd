extends "res://scripts/ui/page.gd"
## The Zenith versions on this computer and those that can be downloaded. Choosing one is all that updating or going back
## is: every version stays in its folder until it is removed here.

const Dlss := preload("res://scripts/core/dlss.gd")
const DlssView := preload("res://scripts/ui/dlss_view.gd")
const Installs := preload("res://scripts/core/installs.gd")
const Paths := preload("res://scripts/core/paths.gd")
const Removal := preload("res://scripts/core/removal.gd")
const Picker := preload("res://scripts/ui/picker.gd")
const Shelf := preload("res://scripts/ui/shelf.gd")
const Markdown := "res://scripts/ui/markdown.gd"

const NAMED := 4  # worlds, packs or add-ons a dialog names, then "and 5 more"
const NO_OPTIONS := "Older than 0.3.2: Safe start and some start options don't work with it."
const LAST := 88.0  # px of the last thing on a download's card: Install, Update or Installed

var _notes: VBoxContainer
var _here: VBoxContainer
var _offered: VBoxContainer
var _library: Label
var _sizes := {}  # folder -> bytes, counted once
var _waiting := false
var _removing := false  # from the press until it is gone: a second press does nothing


func build() -> void:
	subtitle = "An update keeps your worlds and settings"
	var parts := Ui.page_list(12)
	add_child(parts[0])
	var col: VBoxContainer = parts[1]
	_notes = Ui.column()
	_here = Ui.column()
	_offered = Ui.column()
	_library = Ui.label("", Ui.BODY, Ui.MUTED, true)
	var where := Ui.row([_library, Ui.button("Open folder", _open_library), Ui.button("Change", _change_library)])
	for i in [1, 2]:
		(where.get_child(i) as Control).accessibility_name = ["", "Open the library folder", "Change the library folder"][i]
	for c: Control in [_notes, Ui.section("On this computer"), _here, Ui.section("Downloads"), _offered, Ui.section("Library folder"),
			Ui.panel("card", Ui.column([where, Ui.label("New versions are installed here. Changing it doesn't move the ones you have.", Ui.SMALL, Ui.MUTED, true)]))]:
		col.add_child(c)
	for part: String in ["installs", "releases", "game"]:
		(app.get(part) as Object).connect("changed", _refresh_soon)
	app.config.changed.connect(func(_s: String, _k: String) -> void: _refresh_soon())


func header_actions() -> Array[Control]:
	return [Ui.button("Add an existing folder", _add_folder), Ui.button("Check for updates", _look)]


func shown(_args: Dictionary = {}) -> void:
	app.installs.rescan()
	app.releases.refresh(false)
	_refresh()


func _refresh_soon() -> void:
	if _waiting or not is_visible_in_tree():
		return
	_waiting = true
	await get_tree().process_frame
	_waiting = false
	_refresh()


func _refresh() -> void:
	Shelf.refill(self, _fill)


func _fill() -> void:
	Ui.clear(_notes)
	if str(app.releases.error) != "":
		var said := Ui.label(str(app.releases.error), Ui.BODY, Ui.CAPTION, true)
		_notes.add_child(Ui.panel("note", Ui.row([said, Ui.button("Close", app.releases.forget_error)])))
	if app.releases.installing():
		_notes.add_child(Ui.note("%s. You can go on using the launcher; closing it stops the install." % str(app.releases.step)))
	var dir := str(app.config.library_dir())
	_library.text = dir
	_refresh_here()
	_refresh_offered()
	if is_visible_in_tree():
		app.releases.notice.call_deferred()  # what is new has been seen


# --- installed -----------------------------------------------------------------------------------------------------

func _refresh_here() -> void:
	Ui.clear(_here)
	var all: Array = app.installs.list()
	if all.is_empty():
		_here.add_child(Ui.label("No version yet. Install one below, or add a folder you unpacked Zenith into yourself.", Ui.BODY, Ui.MUTED, true))
		return
	var now: Dictionary = app.installs.current()
	for i: Dictionary in all:
		_here.add_child(_install_card(i, Installs.same_path(str(i["dir"]), str(now["dir"]))))


func _install_card(install: Dictionary, in_use: bool) -> Control:
	var dir := str(install["dir"])
	var name := "Zenith %s" % str(install["version"])
	if str(install["channel"]) == "dev":
		name += " (test version)"
	var facts := Ui.label(dir, Ui.SMALL, Ui.MUTED, true)
	var words := Ui.column([Ui.heading(name, Ui.LEAD), facts], 0)
	if app.game.before_options(str(install["version"])):
		words.add_child(Ui.label(NO_OPTIONS, Ui.SMALL, Ui.MUTED, true))
	if in_use and str(app.releases.newer_words()) != "":
		words.add_child(Ui.label(str(app.releases.newer_words()), Ui.BODY, Ui.WARN, true))
	var row := Ui.row([words])
	if in_use:
		row.add_child(Ui.label("In use", Ui.BODY, Ui.GOOD))
	else:
		row.add_child(_named(Ui.button("Use", app.installs.select.bind(dir), "go", "Play starts this version from now on"), dir + "/use", name))
	row.add_child(_named(Ui.button("Open folder", OS.shell_open.bind(dir)), dir + "/folder", name))
	if bool(install["managed"]):
		var remove := Ui.button("Remove", _remove.bind(dir, name), "normal", "Takes it off this computer; asks first")
		remove.disabled = app.game.running() or app.releases.installing() or app.installs.removing() or Installs.files_held()
		row.add_child(_named(remove, dir + "/remove", name))
	else:
		row.add_child(_named(Ui.button("Take off the list", app.installs.forget.bind(dir), "normal", "The folder stays as it is"), dir + "/forget", name))
	for c in row.get_children():
		(c as Control).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_show_size(dir, facts)
	if Dlss.possible():
		_show_dlss(install, name, words)
	return Ui.panel("card_selected" if in_use else "card", row)


## A button that is there once for every version: it keeps the keyboard when the page is drawn again, and a screen reader
## says which version it is for.
static func _named(b: Button, key: String, version: String) -> Control:
	b.accessibility_name = "%s, %s" % [b.text, version]
	return Shelf.name_control(b, key)


func _show_size(dir: String, facts: Label) -> void:
	if not _sizes.has(dir):
		_sizes[dir] = 0
		_sizes[dir] = int(await Installs.on_worker(folder_size.bind(dir)))
		if not is_instance_valid(facts):  # the cards were made again meanwhile
			_refresh_soon()
	if is_instance_valid(facts) and int(_sizes.get(dir, 0)) > 0:
		facts.text = "%s  (%s)" % [dir, Ui.size_text(int(_sizes[dir]))]


## A line with what the version has of NVIDIA DLSS, and the button for it.
func _show_dlss(install: Dictionary, name: String, words: Control) -> void:
	var line := Ui.label("NVIDIA DLSS", Ui.SMALL, Ui.MUTED, true)
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var b := Ui.button("Get DLSS", _open_dlss.bind(install), "dark")
	b.add_theme_font_size_override("font_size", Ui.SMALL)
	_named(b, "dlss " + str(install["dir"]), name)  # (not one the keyboard goes to when another of the version is gone)
	words.add_child(Ui.row([b, line]))
	var state := await Dlss.state(str(install["dir"]))
	var others := await Dlss.others(app.installs.list(), str(install["dir"]))
	if is_instance_valid(line):
		var says := DlssView.short(state, others, Dlss.is_on(app), Dlss.by_automatic(app))
		line.text = "NVIDIA DLSS: " + str(says["text"])
		line.add_theme_color_override("font_color", says["color"])
		b.text = says["button"]
		b.accessibility_name = "%s, NVIDIA DLSS, %s" % [b.text, name]


func _open_dlss(install: Dictionary) -> void:
	await DlssView.open(app, install)
	_refresh()


static func folder_size(path: String) -> int:
	var dir := DirAccess.open(path)
	if dir == null:
		return 0
	var sum := 0
	for f in dir.get_files():
		sum += FileAccess.get_size(path.path_join(f))
	for sub in dir.get_directories():
		if not dir.is_link(path.path_join(sub)):
			sum += folder_size(path.path_join(sub))
	return sum


func _remove(dir: String, name: String) -> void:
	if _removing:
		return
	_removing = true
	var done := busy("Looking for worlds in " + name)
	var sees: Dictionary = await Removal.look(app, dir)
	done.call()
	var worlds: Array = sees["worlds"]
	if str(sees["problem"]) != "":
		await app.message("%s can't be removed now" % name, str(sees["problem"]))
	elif await app.ask("Remove %s?" % name, _what_goes(dir, sees),
			"Remove" if worlds.is_empty() else "Copy it and remove" if worlds.size() == 1 else "Copy them and remove", "danger"):
		done = busy(("Copying your worlds, then removing " if not worlds.is_empty() else "Removing ") + name)
		var why := str(await app.installs.remove(dir, not worlds.is_empty()))
		done.call()
		_sizes.erase(dir)
		var good := "Removed." if worlds.is_empty() else "Removed. %s now." % (
			"The world in it is with your others" if worlds.size() == 1 else "The %d worlds in it are with your others" % worlds.size())
		app.toast(why if why != "" else good, "bad" if why != "" else "good")
	_removing = false


## What the dialog says: first what happens to the worlds, then what goes, and the small print calmer under it.
func _what_goes(dir: String, sees: Dictionary) -> Control:
	var worlds: Array = sees["worlds"]
	var own: PackedStringArray = sees["addons"]
	var first := Ui.label(worlds_line(sees), Ui.LEAD, Ui.GOOD if worlds.is_empty() else Ui.WARN, true)
	first.add_theme_font_override("font", Ui.bold())
	var stays := "Your settings%s carry over to the next version." % (" and the add-ons you installed" if own.is_empty() else "")
	var says: Array = [first]
	if worlds.is_empty():
		says.append(Ui.label("%s kept in a folder of %s own, not in this version. %s" % (
			(["It is", "its"] if int(sees["count"]) == 1 else ["They are" if int(sees["count"]) != 0 else "Worlds are", "their"]) + [stays]), Ui.BODY, Ui.TEXT, true))
	else:
		says.append(Ui.label(some(worlds.map(func(w: Dictionary) -> String: return str(w["title"]))), Ui.BODY, Ui.TEXT, true))
		says.append(Ui.label("The launcher first copies %s into Zenith's worlds folder, never over another world, and removes this version only when every copy is whole. %s" % [
			"it" if worlds.size() == 1 else "them", stays], Ui.BODY, Ui.TEXT, true))
	if bool(sees["reset"]):
		says.append(Ui.label("Zenith's saves folder is set to one in this version. After this it is the usual one again.", Ui.BODY, Ui.TEXT, true))
	var size := int(_sizes.get(dir, 0))
	says.append(Ui.label("This version%s goes to the recycle bin.%s" % [" (%s)" % Ui.size_text(size) if size > 0 else "",
		" To play again, install a version here." if (app.installs.list() as Array).size() == 1 else ""], Ui.BODY, Ui.TEXT, true))
	var small := PackedStringArray([dir])
	for more: Array in [["Model packs", _packs_in(dir)], ["Add-ons", own]]:
		if not (more[1] as PackedStringArray).is_empty():
			small.append("%s that go with it: %s" % [more[0], some(Array(more[1]))])
	small.append("What you put into this folder yourself goes too. " + Ui.BIN_NOTE)
	says.append(Ui.label("\n".join(small), Ui.SMALL, Ui.MUTED, true))
	return Ui.column(says, 10)


## The first thing the dialog says.
static func worlds_line(sees: Dictionary) -> String:
	var here := (sees["worlds"] as Array).size()
	if here > 0:
		return "1 world is in this folder and would be removed with it." if here == 1 else "%d worlds are in this folder and would be removed with it." % here
	match int(sees["count"]):
		-1:
			return "Your worlds are safe."
		0:
			return "You have no worlds in Zenith yet, so none are lost."
		1:
			return "Your world is safe."
		2:
			return "Both of your worlds are safe."
	return "All %d of your worlds are safe." % int(sees["count"])


## "a, b, c, d and 5 more."
static func some(names: Array) -> String:
	names = names.map(func(n: String) -> String: return n if n.length() <= 40 else n.left(39) + "…")
	if names.size() <= NAMED + 1:
		return ", ".join(names) + "."
	return "%s and %d more." % [", ".join(names.slice(0, NAMED)), names.size() - NAMED]


## The names of the player's packs in a version's folder: the launcher installs packs there too, for that version alone.
func _packs_in(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	for p: Dictionary in app.packs.scan(dir.path_join("models")) if app.packs != null else []:
		if bool(p["removable"]) or str(p["kind"]) == "loose":
			out.append(str(p["name"]))
	return out


func _add_folder() -> void:
	Picker.pick(self, "Choose the folder Zenith is in", "", _on_folder)


func _on_folder(dir: String) -> void:
	var why := str(app.installs.add_folder(dir))
	app.toast(why if why != "" else "Added. Press Use to play that version.", "bad" if why != "" else "good")


# --- downloads -----------------------------------------------------------------------------------------------------

func _refresh_offered() -> void:
	Ui.clear(_offered)
	var all: Array = app.releases.list()
	if all.is_empty():
		_offered.add_child(Ui.note(_no_list(), Shelf.name_control(Ui.button("Check for updates", _look), "list/check")))
		return
	var have := {}
	for i: Dictionary in app.installs.list():
		have[str(i["version"])] = true
	var newest := str((app.releases.newest() as Dictionary).get("version", ""))
	var update := str((app.releases.update() as Dictionary).get("version", ""))
	for r: Dictionary in all:
		var version := str(r["version"])
		_offered.add_child(_release_card(r, have.has(version), version == newest, version == update))


## Why there is no list of versions here.
func _no_list() -> String:
	var why := str(app.releases.call("answer")) if app.releases.has_method("answer") else ""
	if (app.net != null and not bool(app.net.call("allowed", true))) or why == "no connection":
		return "No connection, so there is no list of versions yet. \"Check for updates\" tries again when the launcher is online."
	if why != "" and why != "offline":
		return "The list of versions couldn't be had: %s. \"Check for updates\" tries again." % why.trim_suffix(".")
	return "The launcher hasn't got the list of versions yet."


func _release_card(release: Dictionary, have: bool, is_newest: bool, is_update: bool) -> Control:
	var asset: Dictionary = release["asset"]
	var version := str(release["version"])
	var facts: Array = ["Newest"] if is_newest else []
	if int(release["published"]) > 0:
		facts.append(Ui.when_text(int(release["published"])))
	if not asset.is_empty():
		facts.append(Ui.size_text(int(asset["size"])))
	if bool(release["prerelease"]):
		facts.append("test version")
	var card := Ui.column()
	var title := Ui.heading(str(release["title"]), Ui.LEAD)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var words := Ui.column([title, Ui.label(", ".join(facts), Ui.SMALL, Ui.MUTED)], 0)
	if app.game.before_options(version):
		words.add_child(Ui.label(NO_OPTIONS, Ui.SMALL, Ui.MUTED, true))
	var row := Ui.row([words])
	if str(release["notes"]).strip_edges() != "":
		row.add_child(_named(Ui.button("Release notes", _toggle_notes.bind(card, release)), version + "/notes", version))
	if have:
		row.add_child(Ui.label("Installed", Ui.BODY, Ui.GOOD))
	elif asset.is_empty():
		row.add_child(Ui.label("Not for this system", Ui.BODY, Ui.MUTED))
	else:
		var first: bool = is_newest and (app.installs.list() as Array).is_empty()
		var b := Ui.button("Update" if is_update else "Install", app.releases.install.bind(release), "go" if is_update or first else "normal")
		b.disabled = app.releases.installing()
		row.add_child(_named(b, version + "/install", version))
	var last := row.get_child(-1) as Control
	last.custom_minimum_size.x = LAST  # so "Release notes" is at the same place on every card
	if last is Label:
		last.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		last.autowrap_mode = TextServer.AUTOWRAP_WORD
	for c in row.get_children():
		(c as Control).size_flags_vertical = Control.SIZE_SHRINK_CENTER
	card.add_child(row)
	return Ui.panel("note" if is_newest else "card", card)


## The notes under the release, made the first time they are asked for.
func _toggle_notes(card: VBoxContainer, release: Dictionary) -> void:
	if card.get_child_count() > 1:
		var shown_now := card.get_child(1) as Control
		shown_now.visible = not shown_now.visible
		return
	var notes: Control
	if ResourceLoader.exists(Markdown):
		notes = (load(Markdown) as GDScript).call("render", str(release["notes"]))
	else:
		notes = Ui.label(str(release["notes"]), Ui.BODY, Ui.TEXT, true)
	notes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_child(Ui.panel("deep", notes))


func _look() -> void:
	var done := busy("Checking for updates")
	var why := str(await app.releases.refresh(true))
	done.call()
	if why != "":
		app.toast(why, "bad")
	elif (app.releases.update() as Dictionary).is_empty() and not (app.installs.list() as Array).is_empty():
		app.toast("You have the newest version.", "good")


# --- library folder ------------------------------------------------------------------------------------------------

func _open_library() -> void:
	var dir := str(app.config.library_dir())
	DirAccess.make_dir_recursive_absolute(dir)
	OS.shell_open(dir)


func _change_library() -> void:
	Picker.pick(self, "Choose where new versions are installed", str(app.config.library_dir()), choose_library.bind(app))


## Also the Settings page's: versions in the folder used until now stay in the list as folders of the player's.
## "" is the usual folder.
static func choose_library(dir: String, the_app: Control) -> void:
	dir = dir.replace("\\", "/") if dir != "" else Paths.default_library_dir()
	if Installs.same_path(dir, str(the_app.config.library_dir())):
		return
	if the_app.releases.installing():
		the_app.toast("Wait until the install is done.", "warn")
		return
	var own := Installs.in_launcher(dir)
	if own != "":
		the_app.toast(own, "bad")
		return
	if Installs.is_under(dir, str(the_app.factorio.data_dir()).get_base_dir()) or the_app.saves.is_factorios(dir):
		the_app.toast("That folder is Factorio's. Choose another one.", "bad")
		return
	var added: Array = (the_app.config.get_value("library", "added") as Array).duplicate()
	for i: Dictionary in the_app.installs.list():
		if not added.has(i["dir"]):
			added.append(i["dir"])
	the_app.config.set_value("library", "added", added)
	the_app.config.set_value("library", "dir", "" if Installs.same_path(dir, Paths.default_library_dir()) else dir)
