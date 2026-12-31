extends SceneTree
## The home page in every state a player can meet it in, the button at the bottom left, the gear that turns while
## something is waited for, and what moves: in the real window, with made-up versions, worlds and downloads.
##   -s res://tests/home_test.gd -- --scratch=<dir> ...   (launcher/tools/check.py gives the folders)

const Args := preload("res://scripts/core/args.gd")
const Motion := preload("res://scripts/ui/motion.gd")
const Gear := preload("res://scripts/ui/gear.gd")
const Stage := preload("res://scripts/ui/stage.gd")
const OneWindow := preload("res://scripts/core/one_window.gd")
const Paths := preload("res://scripts/core/paths.gd")
const Ui := preload("res://scripts/ui/ui.gd")
const Waiting := preload("res://scripts/ui/waiting.gd")
const Play := preload("res://scripts/pages/play.gd")
const WindowPlace := preload("res://scripts/ui/window_place.gd")

const RELEASE := {"version": "0.3.4", "title": "Zenith 0.3.4", "notes": "", "url": "", "published": 1780000000, "prerelease": false,
	"asset": {"name": "a.zip", "url": "https://example.invalid/a.zip", "size": 600 * 1024 * 1024, "sha256": ""}}

var main: Control
var page: Control
var passed := 0
var failed := 0


## A download that is said to run.
func _job(title: String, got: int, size: int) -> RefCounted:
	var job: RefCounted = (load("res://scripts/core/net.gd") as GDScript).Job.new()
	for p: Array in [["title", title], ["state", "running"], ["got", got], ["size", size], ["speed", 5.0 * 1024 * 1024]]:
		job.set(str(p[0]), p[1])
	return job


func _initialize() -> void:
	_run()


func check(ok: bool, what: String, got: Variant = null) -> void:
	passed += int(ok)
	failed += int(not ok)
	print("%s  %s%s" % ["ok  " if ok else "FAIL", what, "" if ok or got == null else "  " + str(got)])


func _frames(n := 4) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _frames()
	page = main._pages["play"][0]
	await _nothing_installed()
	await _found_here()
	await _installing()
	await _first_world()
	await _worlds()
	await _keyboard()
	await _copying()
	await _running()
	await _pages()
	await _dots()
	await _newer_zenith()
	await _all_news()
	_window_place()
	await _one_window()
	_launchers()
	await _gears()
	await _moves()
	await _no_connection()
	print("%d passed, %d failed" % [passed, failed])
	main.queue_free()
	await _frames()
	quit(1 if failed > 0 else 0)


func _words(node: Node) -> String:
	var out: Array = []
	for c in node.find_children("*", "Control", true, false):
		if (c is Label or c is Button) and (c as Control).is_visible_in_tree():
			out.append(str(c.get("text")))
	return "\n".join(out)


func _cards() -> Array:
	return page._more.get_children().filter(func(c: Control) -> bool: return c.visible).map(func(c: Control) -> String: return (c.find_children("*", "Label", true, false)[0] as Label).text)


func _button(text: String, under: Node = page) -> Button:
	for b in under.find_children("*", "Button", true, false):
		if (b as Button).text == text and (b as Button).is_visible_in_tree():
			return b
	return null


## No connection and nothing downloaded: News and Versions say so, and claim no download.
func _no_connection() -> void:
	var list: Array = main.releases._list
	var answer := str(main.releases._answer)
	main.releases._list = []
	main.releases._answer = "no connection"
	main.releases._asked_at = int(Time.get_unix_time_from_system())  # no page asks again in between
	main.open_page("news")
	await _frames()
	var news: Control = main._pages["news"][0]
	news.shown({})
	await _frames()
	news.app.news.videos._asked = 0
	news._set_kind("release")
	news._fill()
	await _frames()
	var said := _words(news) + " / " + str(news.subtitle)
	said = said.replace("\n", " / ")
	check(said.contains("News shows when the launcher is online.") and said.contains("No connection.") and not said.contains("downloaded earlier") and not said.contains("Nothing here yet"), "no connection and nothing downloaded, News says so", said)
	news._set_kind("")
	main.open_page("versions")
	main.releases.changed.emit()
	await _frames()
	var versions := _words(main._pages["versions"][0]).replace("\n", " / ")
	check(versions.contains("No connection, so there is no list of versions yet."), "and Versions names the reason", versions)
	main.releases._list = list
	main.releases._answer = answer
	main.releases.changed.emit()
	await _frames()


func _nothing_installed() -> void:
	var words := _words(page._stage)
	check(page._next() == "install" and words.contains("Install Zenith") and _button("Install") != null, "nothing installed: the stage installs", words)
	check(words.contains("put into an old Zenith's folder"), "how what is in an old Zenith's folder is kept", words)
	check(main._play.text == "Install" and not main._play.disabled, "and so does the button at the bottom left", main._play.text)
	check(not page._more.visible, "no way to start is offered yet")
	main.open_page("worlds")
	var none := str(main._pages["worlds"][0]._nothing(""))
	check(none.contains("Factorio's own saves show here too.") and not none.contains("copy"), "and Worlds doesn't say what a version that isn't here would do with a save", none)
	main.open_page("play")
	await _frames()
	check(words.contains("Factorio") and words.contains("A world"), "it says what it takes to play", words)
	main.releases._list = [RELEASE]
	main.releases.changed.emit()
	await _frames()
	check(_words(page._stage).contains("Version 0.3.4 is a download of 600.0 MB"), "with the list here it says how large the download is", _words(page._stage))
	for l: Label in page._stage.find_children("*", "Label", true, false):
		if l.text.contains("is a download of"):
			check(l.size.x <= Play.CLEAR and l.get_line_count() in [2, 3], "and ends before the gears", [l.size, l.get_line_count()])


## A Zenith that ran here and isn't in the list: an older one leads to the update, on the stage and at the bottom left.
func _found_here() -> void:
	var dir := Args.value("--scratch=").path_join("found here")
	var note := Paths.zenith_user_dir().path_join("launch.json")
	_file(dir.path_join(Paths.program_name()))
	_file(note, JSON.stringify({"exe": dir.path_join(Paths.program_name()), "pid": -1}))
	var answer := str(main.releases._answer)
	var newest: Array = [RELEASE]
	# [what, its version, the list, asked for just now, why GitHub gave none, the large button, the small one, the bottom left's, a line]
	for c: Array in [
			["an older one", "0.3.3", newest, false, "", "Update to 0.3.4", "Keep 0.3.3", "Update", "You have 0.3.3. Your worlds and settings stay."],
			["an older one, the list is looked at again", "0.3.3", newest, true, "", "Update to 0.3.4", "Keep 0.3.3", "Update", "Zenith 0.3.4 is out"],
			["one of an unknown version", "", newest, false, "", "Update to 0.3.4", "Keep the one I have", "Update", "You have Zenith already. Your worlds and settings stay."],
			["the same", "0.3.4", newest, false, "", "Use that one", "Install the newest", "Install", "There is a Zenith on this computer already"],
			["a newer one", "0.4.0", newest, false, "", "Use that one", "Install the newest", "Install", "There is a Zenith on this computer already"],
			["no list yet", "0.3.3", [], true, "", "Looking…", "Use that one", "Install", "There is a Zenith on this computer already"],
			["the list didn't come", "0.3.3", [], false, "no connection", "Use that one", "Install the newest", "Install", "There is a Zenith on this computer already"],
			["only the list from before, no connection", "0.3.3", newest, false, "no connection", "Use that one", "Install the newest", "Install", "There is a Zenith on this computer already"],
			["nobody asked", "0.3.3", [], false, "", "Use that one", "Install the newest", "Install", "There is a Zenith on this computer already"]]:
		_file(dir.path_join("BUILD.json"), JSON.stringify({"version": c[1]}))
		main.releases._list = c[2]
		main.releases._asking = c[3]
		main.releases._answer = c[4]
		main.releases.changed.emit()
		await _frames()
		var words := _words(page._stage)
		var small := _button(str(c[6]))
		check(page._first.text == c[5] and small != null and small != page._first and words.contains(str(c[8])), "found, %s: %s" % [c[0], c[5]], words)
		check(main._play.text == c[7] and page._first.disabled == (c[5] == "Looking…"), "found, %s: the bottom left says %s" % [c[0], c[7]], main._play.text)
		if str(c[5]).begins_with("Update"):
			check(not words.contains(dir) and small.tooltip_text == dir, "its folder is only told by the small button", [words, small.tooltip_text])
			check(_button("Use that one") == null and _button("Install the newest") == null, "and nothing else is offered", words)
	main.releases._list = newest
	main.releases._answer = ""
	_file(dir.path_join("BUILD.json"), JSON.stringify({"version": "0.3.3"}))
	main.releases.changed.emit()
	await _frames()
	_button("Keep 0.3.3").pressed.emit()
	await _frames()
	var now: Dictionary = main.installs.current()
	check(str(now.get("version", "")) == "0.3.3" and main._play.text == "Play" and _words(main).contains("Zenith 0.3.4 is out"), "Keep takes the old one, and the update is still said", [now, main._play.text])
	main.installs.forget(str(now.get("dir", "")))
	DirAccess.remove_absolute(note)
	main.releases._answer = answer
	main.releases.changed.emit()
	await _frames()
	check(main.installs.current().is_empty() and _button("Install") != null, "(nothing is installed again)")


func _installing() -> void:
	main.releases.step = "Downloading"
	main.releases.changed.emit()
	await _frames()
	check(_button("Cancel") == null and not page._bar.visible, "nothing to cancel while a download that is here already is checked")
	var job := _job("Zenith 0.3.4", 150 * 1024 * 1024, 600 * 1024 * 1024)
	main.releases.job = job
	page._on_job(job)
	main.releases.changed.emit()
	await _frames()
	check(page._next() == "installing" and page._bar.visible and is_equal_approx(page._bar.value, 0.25), "installing: how far the download is", page._bar)
	check(page._bar_words.text == "25 %, 150.0 MB of 600.0 MB, about 2 minutes left", "in words too", page._bar_words.text)
	check(main._play.disabled and main._play.text == "Installing…", "the button at the bottom left waits", main._play.text)
	check(_button("Cancel") != null and page.shows(job), "it can be cancelled there, and the bar under the page isn't doubled")
	var other := _job("An add-on", 1024 * 1024, 2 * 1024 * 1024)
	page._on_job(other)
	other.emit_signal("progress", other)
	check(page._bar_words.text.contains("of 600.0 MB") and page.shows(job) and not page.shows(other), "an add-on's download doesn't take its place", page._bar_words.text)
	_button("Cancel").pressed.emit()
	check(bool(job.get("_cancel")) and not bool(other.get("_cancel")), "and isn't what Cancel stops")
	job.set("got", 595 * 1024 * 1024)
	job.emit_signal("progress", job)
	check(page._bar_words.text.ends_with("less than a minute left"), "it goes on by itself", page._bar_words.text)
	job.set("got", 600 * 1024 * 1024)
	job.set("state", "checking")
	job.emit_signal("progress", job)
	check(page._bar_words.text == "Checking the download", "all here, it is checked: no time left is promised", page._bar_words.text)
	for id: String in ["play", "versions", "settings"]:  # the first two say it themselves (releases.error)
		main.open_page(id)
		var failing := _job("Zenith 0.3.4", 1, 2)
		main.releases.job = failing
		main._on_job(failing)
		failing.set("state", "failed")
		failing.set("error", "no answer")
		var toasts: int = main._toasts.get_child_count()
		failing.emit_signal("finished", failing)
		check(main._toasts.get_child_count() - toasts == int(id == "settings"), "a download that failed is said once, on " + id, main._toasts.get_child_count() - toasts)
	main.open_page("play")
	main.releases.job = null
	main.releases.step = "Unpacking"
	main.releases.changed.emit()
	await _frames()
	check(not page._bar.visible and page._bar_words.text == "Unpacking", "unpacking has no bar, only the gear")
	main.releases.step = ""
	check(Play.time_left(50) == "less than a minute left" and Play.time_left(60) == "about a minute left" and Play.time_left(61) == "about 2 minutes left", "times in words")


func _file(path: String, text := "") -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	FileAccess.open(path, FileAccess.WRITE).store_string(text)


## What is under the title of each news card.
func _under() -> Array:
	var cards: Array = page._news.find_children("*", "PanelContainer", true, false).filter(func(c: PanelContainer) -> bool: return str(c.theme_type_variation).begins_with("Panel_card"))
	return cards.map(func(c: Node) -> String: return (c.find_children("*", "Label", true, false)[1] as Label).text)


func _first_world() -> void:
	var dir := Args.value("--scratch=").path_join("mine")
	_file(dir.path_join(Paths.program_name()))
	_file(dir.path_join("BUILD.json"), JSON.stringify({"version": "0.3.3"}))
	page._use(dir)
	main.factorio._exe = ""
	main.factorio.changed.emit()
	await _frames()
	check(page._next() == "factorio" and _button("Choose Factorio") != null, "Zenith is there, Factorio isn't: that comes next", page._next())
	check(main._play.text == "Play", "Zenith itself can be started all the same", main._play.text)
	_say_factorio()
	await _frames()
	check(page._next() == "new" and _button("New world") != null and _button("Factorio saves") != null, "then a first world", page._next())
	check(_cards() == ["Connect to address", "Model packs", "Guide"], "the cards don't say the same once more", _cards())
	var note := _words(page._notes)
	check(note.contains("Zenith 0.3.4 is out"), "a newer version is named", note)
	var list: Array = main.releases._list
	check(_under().size() > 0 and str(_under()[0]).begins_with("Release, ") and str(_under()[0]).length() > 12, "news says from when it is", _under())
	main.releases._list = [RELEASE.merged({"published": 0}, true)]
	page._refresh_news()
	check(_under().size() > 0 and _under()[0] == "Release", "and nothing about it when that isn't known", _under())
	main.releases._list = list
	page._refresh_news()
	var job := _job("Zenith 0.3.4", 150 * 1024 * 1024, 600 * 1024 * 1024)
	main.releases.step = "Downloading"
	main.releases.job = job
	page._on_job(job)
	main.releases.changed.emit()
	await _frames()
	job.set("got", 300 * 1024 * 1024)
	job.emit_signal("progress", job)
	note = _words(page._notes)
	check(note.contains("50 %, 300.0 MB of 600.0 MB") and page.shows(job) and _button("Cancel", page._notes) != null, "an update's bar moves too, and it can be cancelled there", note)
	var cancel := _button("Cancel", page._notes)
	check(cancel.size.y == cancel.get_combined_minimum_size().y, "with a button no taller than any other", cancel.size)
	check(not main._play.disabled, "Zenith can be played meanwhile")
	main.releases.job = null
	main.releases.step = ""
	main.releases.changed.emit()
	await _frames()


func _say_factorio() -> void:
	main.factorio._searched = true
	main.factorio._exe = "factorio"
	main.factorio._version = "2.1.30"
	main.factorio.changed.emit()


func _worlds() -> void:
	var dir: String = main.saves.zenith_dir()
	var line := ["-c", "import os,sys,time\nfor f,ago in zip(sys.argv[1::2],sys.argv[2::2]): os.utime(f,(time.time()-int(ago),)*2)"]
	for n: Array in [["Old", 400], ["A megabase with a name that is far too long for one line of any card", 300], ["Second", 200], ["Last 'one' #1", 100], ["Oldest", 500]]:
		_file(dir.path_join(str(n[0]) + ".zip"), "no zip")
		line.append_array([dir.path_join(str(n[0]) + ".zip"), str(n[1])])
	OS.execute(Args.value("--python="), line)
	main.saves.changed.emit()
	await _frames()
	while page._worlds_of == null or main.worlds._reading:  # which world each is of; then the page is drawn again
		await process_frame
	await _frames(20)
	var words := _words(page._stage)
	check(page._next() == "continue" and words.contains("Last 'one' #1") and _button("Continue") != null, "with worlds: on with the last one", words)
	check(_cards() == ["New world", "Factorio saves", "Connect to address"], "and the cards say what else there is", _cards())
	var cards: Node = page._worlds.get_child(0) if page._worlds.get_child_count() > 0 else page._worlds
	check(cards.get_child_count() == 3, "three more under it", cards.get_child_count())
	check(_words(cards).contains("Second") and not _words(cards).contains("Oldest"), "the newest ones", _words(cards))
	check((cards.get_child(0).get_child(-1) as Button).accessibility_name == "Play Second", "a card says what it does")
	check(cards.get_child(0).get_child(0).get_child(0).visible, "a world without a picture has the mark instead")
	check(page._more.visible and not (page._more.get_child(0).get_child(-1) as Button).disabled, "other ways to start are there")
	for card: Control in cards.get_children():
		check(card.size.x <= (page.size.x - 28.0) / 3.0 + 1.0, "a long name doesn't make its card wider", card.size.x)
		var labels := card.find_children("*", "Label", true, false)
		var middle: float = (labels[0].get_global_rect().position.y + labels[1].get_global_rect().end.y) * 0.5
		check(absf(middle - card.get_global_rect().get_center().y) <= 1.0, "its words stand in its middle, as its picture does", [middle, card.get_global_rect()])
	await _heights()


## The page in windows of several heights, with all it can have: a newer version, other worlds, news.
func _heights() -> void:
	var before := root.size
	for h: int in [1080, 768, 800, 620, 1080]:
		root.size = Vector2i(1366, h)
		await _frames(12)
		var needs: float = page._all.get_combined_minimum_size().y
		var stage: float = page._stage.size.y
		check(page._notes.visible and page._worlds.visible and page._news.visible, "all of it is there")
		check(not _words(page._notes).contains("Have a look at them"), "the card about the models for mods waits for that of a newer Zenith", _words(page._notes))
		if h > 620:
			check(needs <= page._scroll.size.y, "it fits a window %d high" % h, [needs, page._scroll.size.y])
		# (Without Factorio's typeface the rest is lower, and a window 800 high has room for all of the stage.)
		check(is_equal_approx(stage, page.ROOMY) if h == 1080 or (stage >= page.ROOMY and h > 768) else stage < page.ROOMY, "its stage has the height that is left", [h, stage])
		check(page._big.custom_minimum_size.y == page._stage.custom_minimum_size.y - page.ROUND_IT, "and its picture goes with it", page._big.custom_minimum_size)
	root.size = before
	await _frames(12)


## What a player does with the keyboard, and what a page drawn again leaves alone.
func _keyboard() -> void:
	while main.dialog_open():  # the first start's question
		main.close_dialog()
		await _frames()
	var guide := main._nav["guide"] as Button
	guide.grab_focus()
	main.saves.changed.emit()
	await _frames(6)
	check(root.gui_get_focus_owner() == guide, "a page drawn again leaves the keyboard in the page list", root.gui_get_focus_owner())
	page.first_focus().grab_focus()
	main.saves.changed.emit()
	await _frames(6)
	check(root.gui_get_focus_owner() == page.first_focus() and page.first_focus() != null, "and gives it back to the large button that was made again")
	main.message.call_deferred("Said", "Something.")
	await _frames(6)
	page._refresh()
	await _frames()
	main.close_dialog()
	await _frames(6)
	check(root.gui_get_focus_owner() != null, "with a dialog closed the keyboard has a place, whatever was drawn again behind it")


func _copying() -> void:
	main.game.preparing = true
	main.game.changed.emit()
	await _frames()
	check(main._play.disabled and main._play.text == "Starting…", "a world is copied to be played: Play waits", main._play.text)
	check(not main.game.start(), "and nothing else can start Zenith meanwhile")
	var cards: Array = page._more.get_children().filter(func(card: Control) -> bool: return card.visible)
	check(cards.map(func(card: Control) -> bool: return (card.get_child(-1) as Button).disabled) == [true, false, true], "the list of Factorio's saves can still be opened")
	check((cards[0].get_child(-1) as Button).tooltip_text == main.game.COPYING and cards[0].get_child(0).modulate.a < 0.6 and cards[1].get_child(0).modulate.a == 1.0, "a card that can't be pressed looks it, and says why")
	main.game.preparing = false
	main.game.changed.emit()
	await _frames()
	check(not main._play.disabled and not (page._more.get_child(0).get_child(-1) as Button).disabled and page._more.get_child(0).get_child(0).modulate.a == 1.0, "copied: they can be pressed again")


func _running() -> void:
	var ask: Callable = main.game.ask_running
	var asked := [0]
	main.game.ask_running = func(_pid: int, _exe: String) -> bool:  # this process isn't a Zenith, and the launcher asks every few seconds
		asked[0] += 1
		return true
	main.game._other = OS.get_process_id()
	main.game.changed.emit()
	await _frames()
	check(not main.starting() and main._play.text == "Running", "a Zenith that was open already isn't starting", main._play.text)
	while main.game._asking:
		await process_frame
	main.game._asked_at = -100000  # that question is due now
	await main.game._look()
	check(asked[0] > 0 and not main.starting() and main._play.text == "Running", "nor once it was asked whether it still runs", [asked, main._play.text])
	main.game._other = -1
	main.game.ask_running = ask
	main.game.changed.emit()
	await _frames()
	main.game._pid = OS.get_process_id()
	main.game.changed.emit()
	await _frames()
	check(main.starting() and main._play.text == "Starting…" and _button("Starting…", page) != null, "started: it says so", main._play.text)
	check(main._gear.turning() and not Motion.asleep, "and the gear turns")
	root.focus_exited.emit()
	await _frames()
	check(not main.starting() and main._play.text == "Running" and main._play.disabled, "until its window takes the focus", main._play.text)
	main._play.mouse_entered.emit()
	check(Motion.asleep and not main._gear.turning(), "nothing moves while Zenith runs, under the mouse neither")
	main._play.mouse_exited.emit()
	check(_button("Zenith is running", page) != null and _button("Zenith is running", page).disabled and (page._more.get_child(0).get_child(-1) as Button).disabled, "nothing can be started twice")
	var font: Font = main._play.get_theme_font("font")
	for text: String in ["Install", "Installing…", "Play", "Starting…", "Running"]:
		var wide := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, main._play.get_theme_font_size("font_size")).x
		check(wide / 2.0 + main._gear.size.x + 14.0 < main._play.size.x / 2.0, "\"%s\" has room beside the gear" % text, [wide, main._play.size.x])
	main.game._pid = -1
	main.game.changed.emit()
	page._on_ended(3)
	page._refresh()
	await _frames()
	check(not Motion.asleep and _button("Safe start") != null and _button("Report a bug", page) != null, "after a crash: Safe start and the report", _words(page._notes))
	_button("Close", page._notes).pressed.emit()
	await _frames()
	check(_button("Safe start") == null, "which can be closed")


func _pages() -> void:
	main.open_page("worlds", {"show": "factorio"})
	await _frames()
	var worlds: Object = main._pages["worlds"][0]
	main.open_page("play")
	await _frames()
	_button("All worlds").pressed.emit()
	await _frames()
	check(worlds.get("_filter") == "", "All worlds shows them all, whatever was looked at before", worlds.get("_filter"))
	var path: String = main.saves.zenith_dir().path_join("Second.zip")
	worlds.call("_duplicate", path)
	worlds.call("_duplicate", path)
	while worlds.get("_copying"):
		await process_frame
	worlds.call("_duplicate", path)  # a double click is slower than copying a small world
	await _frames(30)
	var made := DirAccess.get_files_at(main.saves.zenith_dir())
	check(made.has("Second copy.zip") and not made.has("Second copy (2).zip"), "Duplicate pressed twice makes one", made)
	worlds.set("_copied", -10000)
	worlds.call("_duplicate", path)
	while worlds.get("_copying"):
		await process_frame
	check(FileAccess.file_exists(main.saves.zenith_dir().path_join("Second copy (2).zip")), "pressed again later, it makes another")
	for name: String in ["Second copy.zip", "Second copy (2).zip"]:
		DirAccess.remove_absolute(main.saves.zenith_dir().path_join(name))
	root.size = main.SMALLEST
	main.open_page("packs")
	await _frames(20)
	var at: Rect2 = main._body.get_global_rect()
	var done: Callable = main.busy("Looking for something with a long name")
	await _frames()
	check(main._body.get_global_rect() == at and at.end.x <= main.SMALLEST.x, "the gear in the header moves nothing, in the smallest window either", [at, main._body.get_global_rect()])
	done.call()
	for id: String in ["packs", "addons", "versions", "report", "settings", "guide", "worlds", "play"]:
		main.open_page(id)
		await _frames(6)
		check(main._subtitle.get_line_count() == 1, "the line under the title of %s is one line in the smallest window" % id, [main._subtitle.text, main._subtitle.size.x])
	var report: Control = main._pages["report"][0]
	main.open_page("report")
	report.subtitle = report.ABOUT_LOGS
	await _frames()
	check(main._subtitle.get_line_count() == 1, "that over the logs too", main._subtitle.size.x)
	report.subtitle = report.ABOUT_REPORT
	main.open_page("versions")
	var versions: Control = main._pages["versions"][0]
	var release := RELEASE.merged({"notes": "Notes"}, true)
	await _frames(8)
	var places := {}
	for one: Array in [[release, false, false], [release, false, true], [release, true, false], [release.merged({"asset": {}}, true), false, false]]:
		var card: Control = versions._release_card(one[0], one[1], false, one[2])
		versions._offered.add_child(card)
		await _frames()
		places[_button("Release notes", card).global_position.x] = true
		card.queue_free()
	check(places.size() == 1, "Release notes is at the same place on every card", places.keys())
	main.open_page("play")
	await _frames()


func _dots() -> void:
	var list: Object = main._pages_list
	main.releases._list = []
	main.releases.changed.emit()
	check(list._marked == null and not list._news.has(main._nav["news"]), "no mark and no dot while nothing is new", list._news)
	main.releases._list = [RELEASE]
	main.releases.changed.emit()
	check(list._marked == main._nav["versions"] and list._news.has(main._nav["news"]), "a newer Zenith: a mark at Versions, a dot at News")
	main.news.mark_seen()
	check(list._marked == main._nav["versions"] and not list._news.has(main._nav["news"]), "read: the one at News goes")
	main.releases._list = []
	main.releases.changed.emit()


func _offer(version: String) -> void:
	main.releases._list = [] if version == "" else [RELEASE.merged({"version": version, "title": "Zenith " + version}, true)]
	main.releases.changed.emit()
	await _frames()


func _install_of(folder: String, version: String, channel := "public") -> String:
	var dir := Args.value("--scratch=").path_join(folder)
	_file(dir.path_join(Paths.program_name()))
	_file(dir.path_join("BUILD.json"), JSON.stringify({"version": version, "channel": channel}))
	main.installs.add_folder(dir)
	return dir


func _marked() -> bool:
	return main._pages_list._marked == main._nav["versions"]


## A newer Zenith than the one in use: seen from every page, and no nagging once it was set aside.
func _newer_zenith() -> void:
	var list: Object = main._pages_list
	var card: Control = main._newer_zenith
	var old: String = main.installs.current()["dir"]
	main.open_page("play")
	main.config.set_value("versions", "noticed", "")
	await _offer("0.3.3")
	check(not _marked() and not card.visible and list._again.is_stopped(), "the version in use is the newest: nothing")
	await _offer("0.3.4")
	check(_marked() and (main._nav["versions"] as Button).accessibility_description != "", "a newer one: Versions is marked")
	check(not list._again.is_stopped(), "and it glows now and then")
	check(not card.visible and _button("Not now", page._notes) != null, "Play says it in its own line, once, with Not now")
	for id: String in ["worlds", "settings"]:
		main.open_page(id)
		await _frames()
		check(_marked() and card.is_visible_in_tree(), "seen on " + id)
	var words := _words(card)
	check(words.contains("You have 0.3.3.") and words.contains("0.3.4 is new."), "the card says what they have and what is new", words)
	for text: String in ["What's new", "Update", "Not now"]:
		check(_button(text, card) != null and _button(text, card).focus_mode == Control.FOCUS_ALL, "the card has %s, by keyboard too" % text)
	root.size = main.SMALLEST
	await _frames(6)
	check(card.get_global_rect().end.x <= main.SMALLEST.x and card.get_global_rect().end.y <= main.SMALLEST.y, "the card is whole in the smallest window", card.get_global_rect())
	Motion.windowless = false
	Motion.reduce = "off"
	list.pulse()
	check(list._breath != null and list._breath.is_running(), "a glow that moves")
	list.minimised = func() -> bool: return true
	await _frames(3)
	check(not list._breath.is_running() and list._glow == 0.0, "a glow under way ends when the window is minimised", list._glow)
	list.pulse()
	check(not list._breath.is_running() and list._glow == 0.0, "and none starts, nothing is drawn again for it")
	list.minimised = list._is_minimised
	list.pulse()
	Motion.asleep = true
	list.rest()
	list.pulse()
	check(not list._breath.is_running() and list._glow == 0.0, "not while Zenith runs")
	Motion.asleep = false
	main.config.set_value("look", "reduce_motion", "on")
	list.pulse()
	check(not list._breath.is_running() and list._glow == 0.0 and _marked(), "not with Reduce motion, the mark stays")
	main.config.set_value("look", "reduce_motion", "auto")
	Motion.windowless = true
	_button("What's new", card).pressed.emit()
	await _frames()
	check(main.current_page == "news" and card.visible, "What's new opens the notes")
	main.open_page("worlds")
	await _frames()
	_button("Not now", card).grab_focus()
	_button("Not now", card).pressed.emit()
	await _frames()
	check(not card.visible and _marked() and list._again.is_stopped(), "Not now: the glow stops and the mark stays")
	check(root.gui_get_focus_owner() != null, "and the keyboard has a place")
	main.open_page("play")
	await _offer("0.3.4")
	check(not card.visible and list._again.is_stopped(), "asking again brings it back not")
	check(_words(page._notes).contains("Zenith 0.3.4 is out") and _words(page._notes).contains("you play 0.3.3."), "Play still says it", _words(page._notes))
	await _offer("0.3.5")
	check(_button("Not now", page._notes) != null and not list._again.is_stopped(), "until a still newer one comes out")
	main.open_page("versions")
	await _frames(8)
	check(not card.visible and _marked() and list._again.is_stopped(), "the Versions page was seen: the glow stops, the mark stays")
	var versions: Control = main._pages["versions"][0]
	check(_words(versions._here).contains("You play 0.3.3. 0.3.5 is newer."), "the older one in use says so", _words(versions._here))
	check((versions._offered.get_child(0) as Control).theme_type_variation == "Panel_note", "the newest stands out")
	main.releases._answer = "no connection"
	await _offer("0.3.6")
	check(not _marked() and not card.visible and not _words(versions._here).contains("is newer"), "no connection: nothing")
	main.releases._answer = ""
	var newer := _install_of("newer", "0.3.5")
	main.installs.select(old)
	main.open_page("play")
	main.config.set_value("versions", "noticed", "")
	await _offer("0.3.5")
	var note := _words(page._notes)
	check(_marked() and note.contains("Zenith 0.3.5 is installed. You play 0.3.3."), "an older one chosen: it is said, as installed", note)
	check(_button("Use 0.3.5", page._notes) != null and _button("Update", page._notes) == null and not note.contains("MB"), "with Use, and no download or size", note)
	main.open_page("worlds")
	await _frames()
	check(_words(card).contains("Zenith 0.3.5 is installed. You play 0.3.3.") and _button("Use 0.3.5", card) != null and _button("Update", card) == null, "the card too", _words(card))
	if _button("Use 0.3.5", card) != null:
		_button("Use 0.3.5", card).pressed.emit()
		await _frames()
		check(str(main.installs.current()["version"]) == "0.3.5" and not main.releases.installing(), "Use takes that one, and downloads nothing", main.installs.current())
		main.installs.select(old)
	main.open_page("play")
	await _frames()
	_button("Not now", page._notes).pressed.emit()
	await _frames()
	check(not _words(page._notes).contains("is out"), "and after Not now Play doesn't nag who went back", _words(page._notes))
	_button("All news").grab_focus()
	main.installs.select(newer)
	await _frames()
	check(not _marked() and not card.visible, "the newest in use: nothing")
	var trial := _install_of("trial", "0.3.9", "dev")
	main.installs.select(trial)
	await _offer("0.3.6")
	check(not _marked() and not card.visible, "a test version past the newest release: nothing")
	main.installs.select(old)
	main.installs.forget(newer)
	main.installs.forget(trial)
	await _offer("")


## The Play page's way to all the news, with news and without.
func _all_news() -> void:
	main.open_page("play")
	for version: String in ["0.3.4", ""]:
		await _offer(version)
		await _frames(6)
		var all := _button("All news")
		check(all != null and all.focus_mode == Control.FOCUS_ALL and not all.disabled, "All news is there, %s news" % ("with" if version != "" else "without"))
		if all == null:
			return
		all.pressed.emit()
		await _frames()
		check(main.current_page == "news", "and opens the News page", main.current_page)
		main.open_page("play")


func _window_place() -> void:
	check(WindowPlace.fitting(Rect2i(0, 0, 1920, 1040), [Rect2i(0, 0, 1920, 1040)] as Array[Rect2i], 31) == Rect2i(0, 31, 1920, 1009), "a window as large as the screen comes back with its title bar on it")
	var screens: Array[Rect2i] = [Rect2i(0, 0, 1920, 1040), Rect2i(1920, -200, 1280, 1000)]
	for t: Array in [[Rect2i(100, 80, 1280, 800), Rect2i(100, 80, 1280, 800), "as it was"],
			[Rect2i(2000, -100, 1200, 800), Rect2i(2000, -100, 1200, 800), "on the second screen"],
			[Rect2i(5000, 100, 1280, 800), Rect2i(), "its screen is gone"],
			[Rect2i(100, 1039, 1280, 800), Rect2i(100, 240, 1280, 800), "nearly under the taskbar"],
			[Rect2i(-400, 0, 3000, 2000), Rect2i(0, 0, 1920, 1040), "larger than the screen"],
			[Rect2i(), Rect2i(), "never closed before"]]:
		var got: Rect2i = WindowPlace.fitting(t[0], screens)
		check(got == t[1], "the window's place, %s" % t[2], got)


func _one_window() -> void:
	var file := Args.value("--scratch=").path_join("one.cfg")
	var first := OneWindow.new()
	root.add_child(first)
	var called := [0]
	first.asked.connect(func() -> void: called[0] += 1)
	check(first.is_first(file), "the first launcher opens")
	var second := OneWindow.new()
	root.add_child(second)
	var at := Time.get_ticks_msec()
	check(not second.is_first(file), "a second one doesn't, though the first is busy and draws nothing")  # this thread waits here
	check(Time.get_ticks_msec() - at < 1000, "and knows it at once", Time.get_ticks_msec() - at)
	await _frames()
	check(called[0] == 1, "the first is called to come forward", called[0])
	check(not OneWindow.call_other(OneWindow.port_of(file), OneWindow.mark_of(file + "2")), "a launcher with other settings that has the same port isn't meant")
	await _frames()
	check(called[0] == 1 and OneWindow.port_of(file) != OneWindow.port_of(file + "2"), "and doesn't call it")
	var silent := StreamPeerTCP.new()  # says nothing: the next is heard all the same
	silent.connect_to_host("127.0.0.1", OneWindow.port_of(file))
	silent.poll()
	check(not second.is_first(file), "someone who says nothing doesn't keep it from hearing the next")
	root.remove_child(first)
	first.free()
	check(second.is_first(file), "with the first closed it opens")
	root.remove_child(second)
	second.free()
	at = Time.get_ticks_msec()
	check(not OneWindow.call_other(OneWindow.port_of(file), OneWindow.mark_of(file)) and Time.get_ticks_msec() - at < OneWindow.REACH + OneWindow.PATIENCE + 1000, "nobody there: it gives up in its own time", Time.get_ticks_msec() - at)
	var other := TCPServer.new()  # somebody else's program has the port, and says nothing
	other.listen(OneWindow.port_of(file), "127.0.0.1")
	var third := OneWindow.new()
	check(third.is_first(file), "a port taken by another program doesn't keep it shut")
	third.free()
	other.stop()


## The stage's gears reach into one another and never into each other's teeth, however they stand.
func _gears() -> void:
	var stage := Stage.new()
	stage.size = Vector2(1400, 400)
	root.add_child(stage)
	var gear := Gear.picture()  # a fork may have none
	var picture := gear.get_image() if gear != null else Image.create_empty(2, 2, false, Image.FORMAT_RGBA8)
	var solid := func(g: Array, at: Vector2) -> bool:
		var p: Vector2 = ((at - (g[0] as Vector2)).rotated(-float(g[1])) / Stage.SIDE + Vector2(0.5, 0.5)) * picture.get_width()
		return Rect2(Vector2.ZERO, picture.get_size()).has_point(p) and picture.get_pixelv(Vector2i(p)).a > 0.5
	var both := 0
	var deepest := INF
	for step in 12:
		stage._angle = step * PI / 48.0
		var all: Array = stage.gears()
		for i in all.size() - 1:
			var between: Vector2 = ((all[i][0] as Vector2) + (all[i + 1][0] as Vector2)) * 0.5
			deepest = minf(deepest, (all[i][0] as Vector2).distance_to(all[i + 1][0]))
			for x in range(-60, 61, 2):
				for y in range(-60, 61, 2):
					both += int(solid.call(all[i], between + Vector2(x, y)) and solid.call(all[i + 1], between + Vector2(x, y)))
	check(stage.gears().size() == 4 and both == 0, "the big gears never cut into each other", [stage.gears().size(), both])
	check(deepest < Stage.SIDE * Gear.TIP * 1.85, "and mesh", deepest)
	check(gear == null or picture.get_pixel(4, picture.get_height() / 2).a > 0.5 and picture.get_pixel(0, 0).a == 0.0 and picture.get_pixelv(picture.get_size() / 2).a == 0.0, "a tooth points along its angle, as they count on")
	stage._picture = null
	main._gear._picture = null
	stage.queue_redraw()
	main._gear.queue_redraw()
	await _frames(3)  # an error would fail the run
	check(true, "without Zenith's gear a ring is drawn")
	main._gear._picture = Gear.picture()
	stage.queue_free()


## A newer launcher is told of, whoever knows of it.
func _launchers() -> void:
	var own: String = main.own_version()
	var page := "https://github.com/Zenith-3D-Team/Zenith-Launcher/releases/tag/v"
	check(not main._newer.visible and main.newest_launcher().is_empty(), "no word about launchers while nobody knows of one")
	main.releases._launcher = {"version": own, "url": page + own}
	main.releases.changed.emit()
	check(not main._newer.visible, "nor about the one that runs")
	main.releases._launcher = {"version": "98.0.0", "url": page + "98.0.0"}
	main.releases.changed.emit()
	check(main._newer.visible and main._newer.text == "Get launcher 98.0.0" and main.newest_launcher()["url"] == page + "98.0.0", "a newer one on GitHub is", main._newer.text)
	main.catalog._data["launcher"] = {"version": "97.0.0", "url": "https://example.org/97"}
	main.catalog.changed.emit()
	check(main._newer.text == "Get launcher 98.0.0", "an older one in the catalogue changes nothing", main._newer.text)
	main.catalog._data["launcher"] = {"version": "99.0.0", "url": "https://example.org/99"}
	main.catalog.changed.emit()
	check(main._newer.text == "Get launcher 99.0.0" and main.newest_launcher()["url"] == "https://example.org/99", "a newer one does", main._newer.text)
	main.catalog._data["launcher"] = {}
	main.releases._launcher = {"version": "98.0.0", "url": page + "98.0.0", "notes": "New", "asset": {"name": "x.zip", "url": "https://example.invalid/x.zip", "size": 1, "sha256": "ab".repeat(32)}}
	main.self_update.packed = true  # as the program players have
	main.releases.changed.emit()
	check(main._newer.text == "Update launcher" and main._newer_news.visible, "one that can be checked is an update, and says what is new", main._newer.text)
	for s: Array in [["Downloading", "Updating…", true], ["Restarting", "Updating…", true], ["ready", "Restart launcher", false]]:
		main.self_update._step(s[0])
		check(main._newer.text == s[1] and main._newer.disabled == s[2], "the button while %s" % s[0], main._newer.text)
	main.game._pid = 1
	check(main.restart_problem().contains("Close Zenith"), "no restart while Zenith runs", main.restart_problem())
	main.game._pid = -1
	main.saves._copying = 1
	check(main.restart_problem() == main.NOT_NOW, "nor while a world is copied")
	main.saves._copying = 0
	main.releases.step = "Unpacking"
	check(main.restart_problem() == main.NOT_NOW, "nor while Zenith is being installed")
	main.releases.step = ""
	check(main.restart_problem() == "", "else yes", main.restart_problem())
	main.self_update._step("")
	main.self_update.packed = false
	main.releases._launcher = {}
	main.releases.changed.emit()
	check(not main._newer.visible, "and it goes again")


func _moves() -> void:
	check(not Motion.allowed(), "nothing moves without a window")
	Motion.windowless = false
	Motion.reduce = "off"
	check(Motion.allowed(), "it does in one")
	page._was = "installing"
	page._refresh_stage()
	await _frames(3)
	check(page._stage._wanted > 0.0 and page._was != "installing", "Zenith was just installed: the gears get going", page._stage._wanted)
	var angle: float = page._stage._angle
	page._refresh_stage()
	check(page._stage._angle >= angle, "a stage drawn again goes on where its gears were", [angle, page._stage._angle])
	await create_timer(1.7).timeout
	page._refresh_stage()
	check(page._stage._wanted == 0.0, "and come to rest", page._stage._wanted)
	main._play.mouse_entered.emit()
	await _frames(5)
	var at: float = main._gear._angle
	check(main._gear.turning() and at > 0.0, "the gear on Play turns under the mouse", at)
	main._play.mouse_exited.emit()
	await create_timer(0.6).timeout
	check(not main._gear.turning() and not main._gear.is_processing() and main._gear._angle > at, "and runs out when it goes", [main._gear._angle, at])
	main.config.set_value("look", "reduce_motion", "on")
	check(not Motion.allowed(), "Reduce motion stops it at once")
	main._play.mouse_entered.emit()
	at = main._gear._angle
	await _frames(5)
	check(main._gear._angle == at, "that gear too", [main._gear._angle, at])
	main._play.mouse_exited.emit()
	var icon := main.find_child("YouTube", true, false) as Button
	icon.mouse_entered.emit()
	check(icon._tween == null or not icon._tween.is_running(), "an icon stands still with it")
	main.config.set_value("look", "reduce_motion", "off")
	var rest: Vector2 = icon._picture.position
	icon.mouse_entered.emit()
	for i in 50:  # (at most five seconds: a busy PC takes longer)
		await create_timer(0.1).timeout
		if icon._picture.scale.x > 1.0:
			break
	check(icon._picture.scale.x > 1.0 and icon._picture.rotation == 0.0, "else it grows under the mouse, and isn't tilted", icon._picture.scale)
	icon.mouse_exited.emit()
	for i in 50:
		await create_timer(0.1).timeout
		if icon._picture.scale == Vector2.ONE:
			break
	check(icon._picture.scale == Vector2.ONE and icon._picture.position.is_equal_approx(rest), "and goes back", [icon._picture.position, rest])
	main.open_page("worlds")
	var body: Control = main._body
	await _frames(1)
	check(body.offset_transform_position.y > 0.0 and body.position == body.position.round(), "a page slides in without leaving its place", body.offset_transform_position)
	await create_timer(0.4).timeout
	check(body.offset_transform_position == Vector2.ZERO and body.modulate.a == 1.0, "and stands", body.offset_transform_position)
	check(main._pages_list._mark == (main._nav["worlds"] as Button).get_rect(), "the mark is behind the open page's name", main._pages_list._mark)
	for id in ["addons", "packs", "worlds", "play"]:
		main.open_page(id)
	await create_timer(0.4).timeout
	check(main._pages_list._mark == (main._nav["play"] as Button).get_rect() and body.modulate.a == 1.0, "also after quick clicks", main._pages_list._mark)
	var done: Callable = main.busy("Looking")
	var other: Callable = main.busy("Reading")
	var waiting: Waiting = main._waiting
	check(waiting.visible and waiting.modulate.a == 0.0, "what is quick doesn't show the gear")
	await create_timer(0.5).timeout
	check(waiting.modulate.a == 1.0 and waiting.words.text == "Reading" and waiting._gear._angle > 0.0, "what takes longer does, and it turns", waiting._gear._angle)
	other.call()
	check(waiting.visible and waiting.words.text == "Looking", "the gear stays for what is left", waiting.words.text)
	done.call()
	await _frames(2)
	check(not waiting.visible, "and goes with the last")
	await create_timer(0.6).timeout
	check(not waiting._gear.is_processing(), "a gear that stands takes no time")
	Motion.windowless = true
