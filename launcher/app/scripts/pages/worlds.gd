extends "res://scripts/ui/page.gd"
## Every world there is: a card for each at the left, which opens to show its saves, and at the right the chosen save with what
## can be done with it. Everything here means that one save, never a world as a whole.
##
## Where Zenith plays Factorio's saves as they are, all of them are one list, as in Zenith itself, and a world is one card
## wherever its saves lie. For any other Zenith the two folders are two groups, because a save of Factorio's is copied there.
##
## Which world a save is of, core/worlds.gd reads. When that takes longer than a moment the page starts with a card for each
## save; a list that is there already stays until the new one is known, so no world is ever there twice for a while.

const Shelf := preload("res://scripts/ui/shelf.gd")
const Moved := preload("res://scripts/core/moved.gd")
const Worlds := preload("res://scripts/core/worlds.gd")
const Saves := preload("res://scripts/core/saves.gd")
const List := preload("res://scripts/ui/world_list.gd")
const Chosen := preload("res://scripts/ui/world_side.gd")
const Progress := preload("res://scripts/core/progress.gd")
const Forms := preload("res://scripts/pages/world_forms.gd")
const HEADINGS := {"zenith": "Zenith's saves", "factorio": "Factorio's saves (loaded as a copy)", "custom": "Your folders (loaded as a copy)"}
const MOMENT := 0.15  # seconds the first list waits for what is being read
const AGAIN := 3.0  # seconds until a save that is being written is looked at again
const CHANGED := "This save has changed since the list was read, so nothing was done. The list is up to date again."
const GONE := "That save isn't there any more. It may have been moved, renamed or deleted. The list is up to date again."

var _search: LineEdit
var _filters := {}  # "", "zenith", "factorio", "custom" -> its button
var _filter := ""
var _rows: List
var _none: VBoxContainer  # instead of the list
var _will_ask: Label
var _side: Chosen
var _raw: Array = []  # saves.list()
var _all: Array = []  # with what is known of each, as they are shown
var _joined := false  # one list
var _worlds: Array = []  # of the filter and the search: core/worlds.gd group()'s, with {hits: its saves that are looked for, open}
var _chosen := {}
var _index := 0  # its place in its world
var _open := {}  # the ids of worlds that were opened
var _shut := {}  # and of those the player closed while searching: the search doesn't open them again
var _follows := true  # a world was chosen, not one of its saves: when it gets a newer one, that is meant
var _before := {}  # what was chosen when the search began, until something is chosen in it
var _before_follows := true
var _missed := false  # the search came past words that nothing has
var _want := ""  # the path to choose once it is in the list
var _to_sight := false  # it was just found
var _drawn := false
var _moment := 0  # counts up, so that an older timer does nothing
var _give := false  # the search has the keyboard only because there was no list yet
var _forms: Forms
var _progress: Progress
var _new: Button
var _connect: Button
var _folders: Button
var _form: Control  # pages/new_world.gd, while a new world is being chosen
var _under: Array = []  # what it hides
var _about := ""  # the subtitle under that


func build() -> void:
	_forms = Forms.new(self)
	_progress = Progress.new(app)
	_progress.changed.connect(_on_progress)
	_search = LineEdit.new()
	_search.placeholder_text = "Search by name"
	_search.accessibility_name = "Search the worlds and their saves by name"
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.clear_button_enabled = true
	_search.text_changed.connect(_on_search)
	var top := Ui.row([_search])
	var group := ButtonGroup.new()
	for f: Array in [["All", ""], ["Zenith", "zenith"], ["Factorio", "factorio"], ["Custom", "custom"]]:
		var b := Ui.button(str(f[0]), _set_filter.bind(str(f[1])))
		b.theme_type_variation = "Nav"
		b.toggle_mode = true
		b.button_group = group
		_filters[f[1]] = b
		top.add_child(b)
	(_filters[""] as Button).button_pressed = true
	(_filters["custom"] as Button).tooltip_text = "The saves in the folders you added"
	_show_custom()
	Ui.strip(top)
	add_child(top)

	_rows = List.new()
	_rows.picture_of = app.worlds.small
	_rows.pressed.connect(_press)
	_rows.turned.connect(_turn)
	_none = Ui.column()
	_none.visible = false
	var left := Ui.panel("deep", _rows)
	left.add_child(_none)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_side = Chosen.new(app)
	_side.progress = _progress
	_side.asked.connect(_do)
	var split := Ui.row([left, _side], 14)
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(split)
	_will_ask = Ui.label("Zenith will ask once whether to move its own worlds into Factorio's saves folder. They stay in this list either way.", Ui.SMALL, Ui.MUTED, true)
	_will_ask.visible = false
	add_child(_will_ask)

	app.saves.changed.connect(_on_changed)
	app.game.changed.connect(_on_changed)
	app.worlds.read.connect(_on_read)
	app.worlds.pictured.connect(_rows.picture_came)
	get_window().focus_entered.connect(_on_changed)  # Factorio may have saved meanwhile


func header_actions() -> Array[Control]:
	_connect = Ui.button("Connect to address", _forms.join)
	_new = Ui.button("New world", _forms.new_world, "go")
	_folders = Ui.button("Save folders", _forms.folders, "normal", "Show saves from other folders too")
	return [_folders, _connect, _new]


## args: "do": "new" or "join" opens that form, "show": a filter.
func shown(args: Dictionary = {}) -> void:
	_lock()
	_reload()
	if args.has("show"):
		_close_form()
		_set_filter(str(args["show"]))
	match str(args.get("do", "")):
		"new":
			_forms.new_world.call_deferred()
		"join":
			_close_form()
			_forms.join.call_deferred()


func _on_changed() -> void:
	if is_visible_in_tree():
		_lock()
		_reload()


## The form for a new world, in the place of everything else on the page.
func open_form() -> void:
	if _form != null:
		return
	var no: String = app.factorio_run.problem()
	if no != "":
		app.toast(no, "bad")
		return
	_form = (load("res://scripts/pages/new_world.gd") as GDScript).new(app)
	_form.connect("closed", _close_form, CONNECT_DEFERRED)
	_under = (get_children() + [_folders, _connect, _new]).filter(func(c: Node) -> bool: return c is Control and c.visible)
	for c: Control in _under:
		c.visible = false
	add_child(_form)
	title = "New world"
	_about = subtitle
	subtitle = "Everything Factorio's own map generator has"
	app.focus_page()


func _close_form() -> void:
	if _form == null:
		return
	remove_child(_form)
	_form.queue_free()
	_form = null
	for c: Control in _under:
		c.visible = true
	title = "Worlds"
	subtitle = _about
	_reload()
	app.focus_page()


## The keyboard's place when the page is opened: the chosen world, else the search.
func first_focus() -> Control:
	if _form != null:
		return _form.call("first_focus")
	var card := _rows.card_of(str(_chosen.get("path", "")))
	_give = card == null and not _drawn
	return card if card != null else _search


## Only one Zenith runs at a time: nothing is started meanwhile.
func _lock() -> void:
	for b: Button in [_connect, _new]:
		if b != null:
			b.disabled = app.game.running() or app.game.preparing
			b.tooltip_text = app.game.RUNNING if app.game.running() else ""


## Words that nothing has cost the player their choice only until they are gone again.
func _on_search(text: String) -> void:
	_shut.clear()
	_want = ""
	if text.strip_edges() == "":
		if _missed and not _before.is_empty():
			_chosen = _before
			_follows = _before_follows
		_forget_search()
	elif _before.is_empty():
		_before = _chosen
		_before_follows = _follows
	_fill()


func _forget_search() -> void:
	_before = {}
	_missed = false


## The Custom tab is there only for whoever added a folder.
func _show_custom() -> void:
	var there: bool = not (app.saves.folders() as Array).is_empty()
	(_filters["custom"] as Button).visible = there
	if not there and _filter == "custom":
		_filter = ""
		(_filters[""] as Button).button_pressed = true
		_drawn = false  # filled again, whatever is there


func _on_progress() -> void:
	if is_visible_in_tree():
		_fill()
		_side.again()


func _set_filter(filter: String) -> void:
	if not (_filters[filter] as Button).visible:
		filter = ""
	_filter = filter
	(_filters[filter] as Button).button_pressed = true
	_fill()


# --- what there is -----------------------------------------------------------------------------------------------------

## The folders again.
func _reload() -> void:
	_show_custom()
	_raw = app.saves.list()
	if app.worlds.knows(_raw):
		_take()
		return
	app.worlds.look(_raw, _raw)
	if not _all.is_empty():
		return
	_moment += 1
	var mine := _moment
	await get_tree().create_timer(MOMENT).timeout
	if _all.is_empty() and mine == _moment:
		_take()


func _on_read() -> void:
	if is_visible_in_tree():
		_take()


## Shows what is known now, the list only when something in it changed.
func _take() -> void:
	var joined: bool = app.game.in_place()
	var told: Array = app.worlds.told(_raw, joined)
	var now := told.filter(func(s: Dictionary) -> bool: return not s["writing"])
	if now.size() < told.size():
		_look_again()
	# Any folder can be added, and not every zip in it is a save: one that says no world isn't shown.
	now = now.filter(func(s: Dictionary) -> bool: return str(s["source"]) != "custom" or str(s["mark"]) != "")
	if now != _all or joined != _joined or not _drawn:
		_drawn = true
		_joined = joined
		_all = now
		_fill()
	else:
		_show_side()
	_will_ask.visible = _form == null and Moved.will_ask(app, app.saves.zenith_dir())
	_about = _count(app.worlds.knows(_raw))
	if _form == null:
		subtitle = _about
	var marks := {}
	for s: Dictionary in _all:
		marks[s["mark"]] = true
	_progress.look(marks.keys())


func _look_again() -> void:
	_moment += 1
	var mine := _moment
	await get_tree().create_timer(AGAIN).timeout
	if mine == _moment and is_visible_in_tree():
		_reload()


## "36 worlds", or "3 worlds in Zenith, 33 in Factorio"; of saves while nobody knows yet which worlds they are of.
func _count(known: bool) -> String:
	var count := func(source: String) -> int:
		var some := _all.filter(func(s: Dictionary) -> bool: return source in ["", str(s["source"])])
		return Worlds.group(some, _joined).size() if known else some.size()
	var things := func(n: int) -> String: return "%d %s%s" % [n, "world" if known else "save", "" if n == 1 else "s"]
	if _all.is_empty():
		return "None yet"
	if _joined:
		return things.call(count.call(""))
	var added := ", %d in your folders" % count.call("custom") if (_filters["custom"] as Button).visible else ""
	return "%s in Zenith, %d in Factorio%s" % [things.call(count.call("zenith")), count.call("factorio"), added]


# --- the list ----------------------------------------------------------------------------------------------------------

func _fill(reveal := "") -> void:
	if not _drawn or _form != null:
		return
	var had := get_viewport().gui_get_focus_owner() if is_inside_tree() else null  # before anything is hidden
	var ring := had != null and had.has_focus(true)
	var here := had != null and [_rows, _none, _side].any(func(c: Control) -> bool: return c.is_ancestor_of(had))
	var words := _search.text.strip_edges().to_lower()
	_worlds = _found(words)
	_settle()
	_missed = _missed or words != "" and _worlds.is_empty()
	var entries := _entries(words)
	if not entries.is_empty():
		_rows.visible = true
	_side.visible = not _all.is_empty()
	_show_side()
	_rows.fill(entries, str(_chosen.get("path", "")), reveal)
	if _to_sight:
		_to_sight = false
		_rows.to_sight(str(_chosen["path"]))
	_rows.visible = not entries.is_empty()
	_none.visible = entries.is_empty()
	Ui.clear(_none)
	if entries.is_empty():
		_say_none(words)
	elif _give and had == _search and words == "" and _rows.card_of(_chosen["path"]) != null:
		_rows.card_of(_chosen["path"]).grab_focus(true)
	_give = false
	if here and get_viewport().gui_get_focus_owner() == null:
		var to := _rows.card_of(str(_chosen.get("path", "")))
		if to == null:
			to = _new if _all.is_empty() and _new != null and not _new.disabled else _search
		to.grab_focus(not ring)


## The worlds that are looked for. One that is found by the name of a save, not by its own, is open and has only those saves.
func _found(words: String) -> Array:
	var out: Array = []
	for source: String in [""] if _joined else HEADINGS.keys():
		var some := _all.filter(func(s: Dictionary) -> bool: return source in ["", str(s["source"])] and _filter in ["", str(s["source"])])
		for w: Dictionary in Worlds.group(some, _joined):
			w["hits"] = w["saves"]
			if words != "" and not str(w["title"]).to_lower().contains(words):
				w["hits"] = (w["saves"] as Array).filter(func(s: Dictionary) -> bool: return str(s["inside"]).to_lower().contains(words) or str(s["name"]).to_lower().contains(words))
			if (w["hits"] as Array).is_empty():
				continue
			w["open"] = (w["saves"] as Array).size() > 1 and (_open.has(w["id"]) or (w["hits"] as Array).size() < (w["saves"] as Array).size() and not _shut.has(w["id"]))
			out.append(w)
	return out


## The same save stays chosen, also when it was moved to another folder. When it is gone the next one of its world takes its
## place, else the first in the list. A world whose chosen save isn't its newest is open, so what is chosen is always seen.
func _settle() -> void:
	var to := {}
	var of := {}
	var score := 0
	for w: Dictionary in _worlds:
		for s: Dictionary in w["hits"]:
			var fits := 1
			if _want != "" and Saves._key(str(s["path"])) == Saves._key(_want):
				fits = 7
			elif s["path"] == _chosen.get("path"):
				# Written over with another world: who meant the world still means that one.
				var other: bool = _follows and s["world"] != _chosen["world"] and _chosen["mark"] != ""
				fits = 2 if other else 6
			elif not _chosen.is_empty() and s["world"] == _chosen["world"]:
				var moved: bool = s["name"] == _chosen["name"] and s["size"] == _chosen["size"] and s["modified"] == _chosen["modified"]
				fits = 5 if moved else 2 if s["source"] != _chosen["source"] else 4 if s == w["hits"][mini(_index, (w["hits"] as Array).size() - 1)] else 3
			if fits > score:
				score = fits
				to = s
				of = w
	if score == 7:
		_want = ""
		_follows = false
		_to_sight = true
	_chosen = to
	if to.is_empty():
		return
	_follows = _follows or score == 1
	if _follows and score in [3, 4, 5, 6] and not of["open"]:
		_chosen = of["saves"][0]
	elif to != of["saves"][0] and not of["open"]:
		if _shut.has(of["id"]):
			_chosen = of["saves"][0]
		else:
			of["open"] = true
			_open[of["id"]] = true
	_index = maxi(0, (of["saves"] as Array).find(_chosen))


func _entries(words: String) -> Array:
	var out: Array = []
	var last := ""
	for w: Dictionary in _worlds:
		var saves: Array = w["saves"]
		var newest: Dictionary = saves[0]
		if not _joined and _filter == "" and str(newest["source"]) != last:
			last = str(newest["source"])
			out.append({"kind": "heading", "key": last, "title": HEADINGS[last], "about": ""})
		var facts := "%s, %s" % [Ui.when_text(int(newest["modified"])), Ui.size_text(int(newest["size"]))]
		var noted := _progress.facts(str(newest["mark"]))
		if noted.has("ticks"):
			facts += ", %s played" % Progress.WorldFacts.span(int(noted["ticks"]) / Progress.WorldFacts.TICKS)
		out.append({"kind": "world", "packs": _progress.packs(noted).filter(func(p: Dictionary) -> bool: return p["done"]), "key": "world|" + str(w["id"]) if saves.size() > 1 else str(newest["path"]), "title": w["title"], "world": w, "save": newest,
			"open": w["open"], "about": "%d saves, %s" % [saves.size(), facts] if saves.size() > 1 else facts})
		if not w["open"]:
			continue
		var places := Worlds.scattered(saves)
		for s: Dictionary in w["hits"] if words != "" else saves:
			out.append({"kind": "save", "key": s["path"], "title": s["inside"], "world": w, "save": s, "place": Worlds.short_place(s) if places else "",
				"about": "%s, %s" % [Ui.when_text(int(s["modified"]), true), Ui.size_text(int(s["size"]))]})
	return out


func _say_none(words: String) -> void:
	_none.add_child(Ui.empty(_nothing(words), "worlds"))
	if words == "" and not _filter in ["factorio", "custom"] and not (app.saves.backups() as Array).is_empty():
		var back := Ui.button("Backups", _forms.show_backups.bind({}), "normal", "Copies you made with Back up")
		back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_none.add_child(back)


func _nothing(words: String) -> String:
	if words != "":
		return "No world has that in its name, and no save of one. Clear the search to see them all."
	if _filter == "factorio":
		return "Factorio has no saves on this computer."
	if _filter == "custom":
		if not app.worlds.knows(_raw):
			return "Looking through your folders."
		return "There are no Factorio saves in the folders you added. Save folders shows which they are."
	return "There are no worlds yet. Press New world to make one, or Connect to address for a server on another computer.\nFactorio's own saves show here too%s." % ("" if app.game.in_place() or (app.installs.current() as Dictionary).is_empty() else ": Zenith plays a copy of them")


## A world's card means its newest save. Pressed again, or when it is open, it opens and closes.
func _press(entry: Dictionary) -> void:
	var several: bool = entry["kind"] == "world" and (entry["world"]["saves"] as Array).size() > 1
	if several and (entry["open"] or entry["save"]["path"] == _chosen.get("path")):
		if entry["open"]:
			_chosen = entry["save"]
		_turn(entry, not entry["open"])
	else:
		_choose(entry["save"])
		_follows = several


## Closed, a world means its newest save again.
func _turn(entry: Dictionary, open: bool) -> void:
	var id := str(entry["world"]["id"])
	if open:
		_open[id] = true
		_shut.erase(id)
	else:
		_open.erase(id)
		if _search.text != "":
			_shut[id] = true
		_forget_search()
		if (entry["world"]["saves"] as Array).any(func(s: Dictionary) -> bool: return s["path"] == _chosen.get("path")):
			_chosen = entry["save"]
			_follows = true
	_fill(str(entry["key"]) if open else "")


func _choose(save: Dictionary) -> void:
	_want = ""
	if _is_gone(str(save["path"])):
		return
	_chosen = save
	_follows = false
	_forget_search()
	for w: Dictionary in _worlds:
		if (w["saves"] as Array).has(save):
			_index = (w["saves"] as Array).find(save)
	if _rows.index_of(str(save["path"])) < 0:  # in a world that is closed
		_fill()
		return
	_rows.mark(str(save["path"]))
	_show_side()


func _show_side() -> void:
	for w: Dictionary in _worlds:
		if (w["saves"] as Array).has(_chosen):
			_side.show_save(_chosen, w)
			return
	_side.show_save({}, {})


# --- actions -------------------------------------------------------------------------------------------------------

func _do(what: String) -> void:
	var save := _chosen
	var path := str(save["path"])
	_follows = _follows and what == "play"
	if what == "folder" or not (_is_gone(path) if what == "backups" else _is_other(save)):
		match what:
			"play":
				_play(path)
			"back up":
				_back_up(path)
			"duplicate":
				if str(save["source"]) == "factorio":
					_once("Copying", app.worlds.duplicate.bind(save), "Copied. The copy is among Zenith's saves.")
				else:
					_duplicate(path)
			"rename":
				_forms.rename(save)
			"mods":
				_forms.mods(save)
			"delete":
				_forms.delete(save, _all.filter(func(s: Dictionary) -> bool: return s["world"] == save["world"]).size() - 1)
			"backups":
				_forms.show_backups(save)
			"folder":
				OS.shell_show_in_file_manager(path if FileAccess.file_exists(path) else path.get_base_dir())


## Zenith may be moving saves while the page shows them: then that is said, and the list is read again.
func _is_gone(path: String) -> bool:
	if FileAccess.file_exists(path):
		return false
	app.toast(GONE, "warn")
	_reload()
	return true


## Gone, or not as its card says: Factorio writes over its autosaves, maybe with another world. Asked just before anything is
## done to it, also when a question came first.
func _is_other(save: Dictionary) -> bool:
	var path := str(save["path"])
	if _is_gone(path):
		return true
	if int(FileAccess.get_modified_time(path)) == int(save["modified"]) and int(FileAccess.get_size(path)) == int(save["size"]):
		return false
	app.toast(CHANGED, "warn")
	_reload()
	return true


func _play(path: String) -> void:
	if app.game.preparing:
		return
	if (app.installs.current() as Dictionary).is_empty():
		app.open_page("versions")
		app.toast("Install Zenith first.", "warn")
		return
	app.game.play_save(path)


const PRESS := 700  # ms in which a second press belongs to the first: a small world is copied before a double click is over
var _copying := false  # a world is backed up or duplicated: pressed twice, that would make two
var _copied := -PRESS  # when the last one was done


func _tell(why: String, done: String) -> void:
	app.toast(why if why != "" else done, "bad" if why != "" else "good")
	if why != "":
		_reload()  # it may have been moved meanwhile


func _back_up(path: String) -> void:
	_once("Backing up", app.saves.backup.bind(path), "Backed up.")


func _duplicate(path: String) -> void:
	_once("Copying", app.saves.duplicate.bind(path), "Copied.")


func _once(doing: String, work: Callable, did: String) -> void:
	if _copying or Time.get_ticks_msec() - _copied < PRESS:
		return
	_copying = true
	var done := busy(doing)
	var why := str(await work.call())
	done.call()
	_copying = false
	_copied = Time.get_ticks_msec()
	_tell(why, did)


## Chooses a save as soon as it is in the list, whatever that was searched for.
func _show_save(path: String) -> void:
	_want = path
	_search.text = ""
	_shut.clear()
	_forget_search()
	_set_filter("")
