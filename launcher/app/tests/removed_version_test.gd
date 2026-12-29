extends "res://tests/worlds_test.gd"
## A world is played, the version it was played with is removed, and the world is pressed in the list: the launcher ended there.
## It wasn't the version: what the page then has to say of a world that was played didn't come to rest (_rests()). With the real
## pages, made-up versions and saves; no Zenith is started.
##   -s res://tests/removed_version_test.gd -- --scratch=<dir> ...   (launcher/tools/check.py gives the folders)

const FIRST := "0.1.0"


func _run() -> void:
	_set_up()
	_make([
		_one(theirs.path_join("Alpha.zip"), "a", 500000, true), _one(theirs.path_join("_autosave1.zip"), "a", 400000), _one(theirs.path_join("2.0 menu spot.zip"), "a", 300000, true),
		_one(theirs.path_join("Beta.zip"), "b", 600000, true), _one(theirs.path_join("Plain.zip"), "", 800000),
		_one(mine.path_join("_autosave1.zip"), "a", 250000), _one(mine.path_join("Delta.zip"), "d", 100000)])
	main = await _launcher()
	main.installs.select(_zenith(NEW))
	for title: String in ["2.0 menu spot", "Beta", "Delta"]:
		await _once_more(title)
	await _rests()
	print("%d passed, %d failed" % [passed, failed])
	main.queue_free()
	await _frames()
	quit(1 if failed > 0 else 0)


func _once_more(title: String) -> void:
	_file(_zenith(FIRST).path_join(Paths.program_name()))
	_file(_zenith(FIRST).path_join("BUILD.json"), JSON.stringify({"version": FIRST, "channel": "public"}))
	_file(_zenith(FIRST).path_join(Installs.MARKER))
	main.open_page("versions")
	main.installs.select(_zenith(FIRST))
	await _frames()
	main.open_page("worlds")
	page = main._pages["worlds"][0]
	await _frames(40)
	await _click(title)
	var play: Button = null
	for b: Button in page._side.find_children("*", "Button", true, false):
		if b.text.begins_with("Play"):
			play = b
	await _push(play)
	await _frames(40)
	check(not lines.is_empty(), "%s is played with %s" % [title, FIRST], lines)
	var save: Dictionary = page._chosen
	_file(Facts.file_of(str(save["mark"])), JSON.stringify({"format": 1, "id": save["mark"], "ticks": 216000, "written": 1790000000,
		"science": {"all": ["automation-science-pack", "logistic-science-pack"], "done": ["automation-science-pack"]}}))
	lines.clear()
	main.game._pid = -1
	main.game.changed.emit()
	main.game.ended.emit(0)
	await _frames(20)
	main.open_page("versions")
	await _frames(20)
	main._pages["versions"][0]._remove(_zenith(FIRST), "Zenith " + FIRST)
	await _frames(20)
	await _push(_button("Remove", main._dialogs))
	await _frames(60)
	check(not DirAccess.dir_exists_absolute(_zenith(FIRST)), FIRST + " is gone")
	main.open_page("worlds")
	await _frames(40)
	for n in 4:
		await _click(title)
	check(true, "%s is pressed, and the launcher is still there" % title)


func _click(title: String) -> void:
	for i: int in page._rows._cards:
		if page._rows.entries[i]["kind"] == "world" and page._rows.entries[i]["title"] == title:
			await _push(page._rows._cards[i])
			return
	check(false, title + " is in sight", _list())


func _push(c: Control) -> void:
	if c == null:
		check(false, "there is something to press")
		return
	c.grab_focus(true)
	(c as Button).pressed.emit()
	await _frames(10)


## What is shown of a world comes to rest, however high the window is and whichever was shown before it. With a scroll bar that
## takes its room from the words these can need one line more: no bar without it, a bar with it, and so on in one frame, until
## Godot's queue of messages is full and the launcher ends. It gives up before Godot would.
func _rests() -> void:
	const MOST := 200
	var side: Control = page._side
	var list: VBoxContainer = side._facts
	var turns := [0]
	list.minimum_size_changed.connect(func() -> void:
		turns[0] += 1
		if turns[0] == MOST:
			list.minimum_size_changed.disconnect(side._fit))
	var short: Dictionary = page._worlds.filter(func(w: Dictionary) -> bool: return w["title"] == "Plain")[0].duplicate(true)
	var played := short.duplicate(true)
	played["saves"].append(short["saves"][0].duplicate())
	for save: Dictionary in played["saves"]:
		save["path"] += "x"  # another one, which was played
		save["started"] = int(Time.get_unix_time_from_system())
	# A planet that needs a second line only beside a scroll bar, whatever font there is: it has 166 px without one, 156 with one.
	var edge := "Vulcanus "
	while main.theme.default_font.get_string_size(edge, HORIZONTAL_ALIGNMENT_LEFT, -1, Ui.SMALL).x < 160.0:
		edge += "i" if edge.length() % 6 else " "
	var before := root.size
	var never: Array = []
	var most := 0
	for high in range(550, 800, 5):
		root.size = Vector2i(1056, high)
		for planets: Array in [["Nauvis", "Vulcanus", "Fulgora"], [edge]]:
			side._noted[""] = ["", {}]
			side.show_save(short["saves"][0], short)
			await _frames(3)
			side._noted[""] = ["", {"written": 1789809934, "planets": planets}]
			turns[0] = 0
			side.show_save(played["saves"][0], played)
			await _frames(3)
			most = maxi(most, turns[0])
			if turns[0] >= MOST:
				never.append([high, planets.size()])
				list.minimum_size_changed.connect(side._fit)
	root.size = before
	await _frames()
	check(await _lists() < 30, "and so does every list that scrolls in a room of one height")
	check(never.is_empty() and most < 30, "beside the list a world that was played comes to rest at every height of the window", [most, never])


## The most turns a list of Ui's needs whose words are a line higher beside a scroll bar, in rooms about as high as they are.
func _lists() -> int:
	var most := 0
	for made: Array in [Ui.scroll_list(), Ui.page_list()]:
		var room := MarginContainer.new()
		room.add_child(made[0])
		root.add_child(room)
		var words := Ui.label("", Ui.BODY, Ui.TEXT, true)
		(made[1] as Control).add_child(words)
		var turns := [0]
		words.resized.connect(func() -> void:
			turns[0] += 1
			if turns[0] == 200:
				words.text = "")
		for high in range(60, 130, 5):
			for wide in range(200, 260, 6):
				words.text = "short"
				room.size = Vector2(wide, high)
				await _frames(2)
				turns[0] = 0
				words.text = "Nauvis, Vulcanus, Fulgora, Gleba and Aquilo, all of them built on or visited, one after another"
				await _frames(2)
				most = maxi(most, turns[0])
		room.queue_free()
	return most
