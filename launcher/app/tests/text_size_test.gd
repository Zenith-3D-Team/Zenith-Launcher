extends SceneTree
## Plus and minus change the size of the launcher's text on every page, with Ctrl while somebody types too, and Ctrl+0
## brings it back. Drawn nowhere, offline; the screens are made up.
##   -s res://tests/text_size_test.gd -- --scratch=<dir> ...   (launcher/tools/check.py gives the folders)

const Args := preload("res://scripts/core/args.gd")
const Config := preload("res://scripts/core/config.gd")
const Paths := preload("res://scripts/core/paths.gd")
const TextSize := preload("res://scripts/ui/text_size.gd")

const FULL_HD := Rect2i(0, 31, 1920, 1001)  # 1920x1080 without the taskbar and a title bar
const LAPTOP := Rect2i(0, 31, 1366, 689)

var _passed := 0
var _failed := 0
var _app: Control


func check(ok: bool, what: String, more: Variant = "") -> void:
	_passed += int(ok)
	_failed += int(not ok)
	print("ok    " + what if ok else "FAIL  %s  %s" % [what, more])


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var scratch := Args.value("--scratch=").replace("\\", "/")
	if scratch == "" or not Paths.config_file().replace("\\", "/").begins_with(scratch):
		print("FAIL  give --scratch, and the other folders inside it: ", Paths.config_file())
		quit(1)
		return
	OS.set_environment("ZENITH_NO_FACTORIO", "1")
	_which_keys()
	root.size = Vector2i(1280, 800)
	await _open(FULL_HD)
	await _every_page()
	await _typing()
	await _limits()
	await _setting()
	await _largest_in_the_smallest_window()
	await _small_screen()
	await _moved_to_a_smaller_screen()
	await _started_again()
	print("%d passed, %d failed" % [_passed, _failed])
	await _close()
	quit(1 if _failed > 0 else 0)


func _open(screen: Rect2i) -> void:
	_app = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	_app.screen_is = screen
	root.add_child(_app)
	await _frames(10)
	(_app.game.get_child(0) as Timer).stop()
	while _app.dialog_open():
		_app.close_dialog()
		await _frames()


func _close() -> void:
	_app.queue_free()
	await _frames()


func _frames(n := 6) -> void:
	for i in n:
		await process_frame


# --- keys --------------------------------------------------------------------------------------------------------------

## `types`: what it writes, "" with Ctrl; `label`: what is printed on it. `mods`: "ctrl", "shift", "alt", "meta".
static func _event(key: Key, types := "", mods := [], label := KEY_NONE) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = key
	e.key_label = label if label != KEY_NONE else key
	e.unicode = types.unicode_at(0) if types != "" else 0
	e.ctrl_pressed = "ctrl" in mods
	e.shift_pressed = "shift" in mods
	e.alt_pressed = "alt" in mods
	e.meta_pressed = "meta" in mods
	e.pressed = true
	return e


func _press(e: InputEventKey) -> void:
	root.push_input(e)
	var up := e.duplicate() as InputEventKey
	up.pressed = false
	root.push_input(up)
	await _frames(4)


func _plus() -> void:
	await _press(_event(KEY_KP_ADD, "+"))


func _minus() -> void:
	await _press(_event(KEY_KP_SUBTRACT, "-"))


func _reset() -> void:
	await _press(_event(KEY_0, "", ["ctrl"]))


func _which_keys() -> void:
	var cases := [
		["+ with Shift, US", _event(KEY_EQUAL, "+", ["shift"]), TextSize.BIGGER],
		["= , US", _event(KEY_EQUAL, "="), TextSize.BIGGER],
		["+ of a German keyboard", _event(KEY_PLUS, "+"), TextSize.BIGGER],
		["+ on a key with another name", _event(KEY_BRACKETRIGHT, "+"), TextSize.BIGGER],
		["+ of the number pad", _event(KEY_KP_ADD, "+"), TextSize.BIGGER],
		["Ctrl and =", _event(KEY_EQUAL, "", ["ctrl"]), TextSize.BIGGER],
		["Ctrl, Shift and =", _event(KEY_EQUAL, "", ["ctrl", "shift"]), TextSize.BIGGER],
		["Ctrl and + of a German keyboard", _event(KEY_BRACKETRIGHT, "", ["ctrl"], KEY_PLUS), TextSize.BIGGER],
		["Ctrl and + of the number pad", _event(KEY_KP_ADD, "", ["ctrl"]), TextSize.BIGGER],
		["-", _event(KEY_MINUS, "-"), TextSize.SMALLER],
		["- of a German keyboard", _event(KEY_SLASH, "-", [], KEY_MINUS), TextSize.SMALLER],
		["- of the number pad", _event(KEY_KP_SUBTRACT, "-"), TextSize.SMALLER],
		["Ctrl and -", _event(KEY_MINUS, "", ["ctrl"]), TextSize.SMALLER],
		["Ctrl and - of a French keyboard", _event(KEY_6, "", ["ctrl"], KEY_MINUS), TextSize.SMALLER],
		["Ctrl and - of the number pad", _event(KEY_KP_SUBTRACT, "", ["ctrl"]), TextSize.SMALLER],
		["Ctrl and 0", _event(KEY_0, "", ["ctrl"]), TextSize.RESET],
		["Ctrl and 0 of the number pad", _event(KEY_KP_0, "", ["ctrl"]), TextSize.RESET],
		["0 alone", _event(KEY_0, "0"), TextSize.NOTHING],
		["_ , Shift and -", _event(KEY_MINUS, "_", ["shift"]), TextSize.NOTHING],
		["~ , Alt Gr and + of a German keyboard", _event(KEY_PLUS, "~", ["ctrl", "alt"]), TextSize.NOTHING],
		["the Windows key and +, its magnifier", _event(KEY_EQUAL, "", ["meta"]), TextSize.NOTHING if OS.get_name() != "macOS" else TextSize.BIGGER],
		["a letter", _event(KEY_P, "p"), TextSize.NOTHING],
		["Ctrl and a letter", _event(KEY_F, "", ["ctrl"]), TextSize.NOTHING],
	]
	for c: Array in cases:
		check(TextSize.asked(c[1]) == c[2], str(c[0]), TextSize.asked(c[1]))


# --- in the window -----------------------------------------------------------------------------------------------------

func _size() -> int:
	return int(_app.config.get_value("look", "text_size"))


func _factor() -> int:
	return roundi(root.content_scale_factor * 100.0)


## The notes that are there about the size.
func _notes() -> Array:
	return (_app.get("_toasts") as Node).find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text).filter(func(t: String) -> bool: return t.begins_with("Text size"))


func _every_page() -> void:
	for p: Array in _app.PAGES:
		_app.open_page(str(p[0]))
		await _frames()
		await _plus()
		var up := [_size(), _factor(), _notes()]
		await _minus()
		check(up == [110, 110, ["Text size 110%"]] and [_size(), _factor(), _notes()] == [100, 100, ["Text size 100%"]], "%s: plus, then minus, each with one note" % p[1], [up, _size(), _factor(), _notes()])
	_app.open_page("worlds")
	await _frames()
	var search := root.gui_get_focus_owner() as LineEdit
	await _press(_event(KEY_SHIFT, "", ["shift"]))
	await _press(_event(KEY_EQUAL, "+", ["shift"]))
	check(search != null and search.text == "" and _size() == 110, "a page that opens with the keyboard in its search field: nobody types there yet", [search, _size()])
	await _press(_event(KEY_A, "a"))
	await _press(_event(KEY_EQUAL, "+", ["shift"]))
	check(search.text == "a+" and _size() == 110, "and as soon as somebody does, plus is typed", [search.text, _size()])
	search.text = ""
	search.text_changed.emit("")
	await _reset()
	_app.open_page("packs")
	await _press(_event(KEY_EQUAL, "", ["ctrl"]))
	await _press(_event(KEY_EQUAL, "", ["ctrl"]))
	check([_size(), _factor()] == [120, 120], "with Ctrl held too", [_size(), _factor()])
	await _reset()
	check([_size(), _factor(), _notes()] == [100, 100, ["Text size 100%"]], "Ctrl+0: as it was", [_size(), _factor(), _notes()])
	var held := _event(KEY_KP_ADD, "+")
	held.echo = true
	root.push_input(held)
	await _frames()
	check(_size() == 100, "a key that is held doesn't run away", _size())
	_app.confirm("A question?", "It stands over the page.")
	await _frames()
	await _plus()
	check(_size() == 110 and _app.dialog_open(), "over a question too")
	_app.close_dialog()
	await _reset()


func _typing() -> void:
	_app.open_page("addons", {"tab": "official"})
	await _frames()
	var find: LineEdit = _app.get("_pages")["addons"][0].get("_official").get("_find")
	find.grab_focus()
	find.edit()
	await _frames()
	await _press(_event(KEY_KP_ADD, "+"))
	await _press(_event(KEY_EQUAL, "="))
	await _press(_event(KEY_MINUS, "-"))
	check(find.text == "+=-" and _size() == 100, "in a search field plus and minus are typed", [find.text, _size()])
	await _press(_event(KEY_EQUAL, "", ["ctrl"]))
	check(find.text == "+=-" and _size() == 110 and root.gui_get_focus_owner() == find, "with Ctrl they change the size there, and type nothing", [find.text, _size()])
	await _press(_event(KEY_MINUS, "", ["ctrl"]))
	await _press(_event(KEY_KP_ADD, "", ["ctrl"]))
	await _reset()
	check(find.text == "+=-" and _size() == 100, "and Ctrl+0 too", [find.text, _size()])
	find.text = ""
	find.text_changed.emit("")
	await _press(_event(KEY_KP_ADD, "+"))
	check(find.text == "+" and _size() == 100, "also as the first sign, once somebody has typed there", [find.text, _size()])
	find.unedit()
	await _plus()
	check(_size() == 100, "nor does plus alone while the field has the keyboard", _size())
	find.text = ""
	find.text_changed.emit("")
	find.release_focus()


func _limits() -> void:
	for i in 12:
		await _plus()
	check([_size(), _factor(), _notes()] == [150, 150, ["Text size 150%, the largest there is"]], "it ends at 150%, and says so", [_size(), _factor(), _notes()])
	for i in 12:
		await _minus()
	check([_size(), _factor(), _notes()] == [80, 80, ["Text size 80%, the smallest there is"]], "and at 80%", [_size(), _factor(), _notes()])
	await _reset()


func _setting() -> void:
	_app.open_page("settings", {"group": "Launcher"})
	await _frames()
	var row: Dictionary = _app.get("_pages")["settings"][0].get("_rows")["look/text_size"]
	var choice := (row["box"] as Node).find_children("*", "OptionButton", true, false)[0] as OptionButton
	await _plus()
	check(choice.is_visible_in_tree() and choice.text == "110%", "the setting shows what the keys chose", choice.text)
	check((row["box"] as Node).find_children("*", "Label", true, false).any(func(l: Label) -> bool: return l.text.contains("+ and - keys") and l.text.contains("Ctrl+0")), "and names the keys")
	var last := choice.item_count - 1
	choice.select(last)
	choice.item_selected.emit(last)
	await _frames()
	check([_size(), _factor(), choice.text] == [150, 150, "150%"], "chosen there, it is the same", [_size(), _factor(), choice.text])
	await _minus()
	check(_size() == 140 and choice.text == "140%", "and the keys go on from it", [_size(), choice.text])
	(row["reset"] as BaseButton).pressed.emit()
	await _frames()
	check([_size(), _factor()] == [100, 100], "Reset", [_size(), _factor()])


## What sticks out of the window at the right.
func _outside(page: Control) -> Array:
	var room := root.get_visible_rect()
	return page.find_children("*", "Control", true, false).filter(func(c: Control) -> bool:
		return c.is_visible_in_tree() and c.size.x > 0.0 and c.get_global_rect().end.x > room.end.x + 0.5).map(func(c: Control) -> String: return "%s %s" % [page.get_path_to(c), c.get_global_rect()])


func _largest_in_the_smallest_window() -> void:
	_app.open_page("play")
	root.size = Vector2i(_app.SMALLEST)
	root.position = Vector2i(900, 300)
	await _frames()
	for i in 5:
		await _plus()
	check(FULL_HD.encloses(Rect2i(root.position, root.size)), "a window at the edge of the screen doesn't grow over it", [root.position, root.size])
	check(_size() == 150 and Vector2i(root.get_visible_rect().size) == Vector2i(_app.SMALLEST) and root.size == Vector2i(1440, 930) and root.min_size == root.size,
		"the smallest window at the largest size: it gets larger, and what is in it has the same room", [_size(), root.size, root.min_size, root.get_visible_rect()])
	for p: Array in _app.PAGES:
		_app.open_page(str(p[0]))
		await _frames(12)
		check(_outside(_app).is_empty(), "%s: nothing is cut off" % p[1], _outside(_app).slice(0, 4))
	var play := _app.get("_play") as Control
	check(root.get_visible_rect().encloses(play.get_global_rect()), "Play is in sight", play.get_global_rect())
	for at: Array in [["addons", "official", "_official", "cozy-shaders"], ["packs", "mods", "_mods", "cargo-ships-models"]]:
		_app.open_page(at[0], {"tab": at[1], "entry": at[3]})
		await _frames(12)
		var shelf: Control = _app.get("_pages")[at[0]][0].get(at[2])
		var back: Button = shelf.get("_close")
		check(str(shelf.get("_open")) == at[3] and back.text == "Back to the list" and root.get_visible_rect().encloses(back.get_global_rect()) and _outside(shelf).is_empty(), "%s: details have the page, with the way back in sight" % at[1], [back.text, back.get_global_rect(), _outside(shelf).slice(0, 4)])
		check((shelf.get("_detail_scroll") as Control).size.y > 200.0, "and room to read", (shelf.get("_detail_scroll") as Control).size)
		await _press(_event(KEY_ESCAPE))
		check(str(shelf.get("_open")) == "", "Esc goes back")
	root.size = Vector2i(1920, 1001)
	await _frames()
	_app.open_page("addons", {"tab": "official", "entry": "cozy-shaders"})
	await _frames(12)
	var wide: Control = _app.get("_pages")["addons"][0].get("_official")
	check((wide.get("_side") as Control).is_visible_in_tree() and _outside(wide).is_empty(), "in a window with room the list stands beside them at 150% too", _outside(wide).slice(0, 4))
	await _reset()
	check(root.size == Vector2i(1920, 1001) and root.min_size == Vector2i(_app.SMALLEST), "smaller again: the window stays as it is, and can be made as small as before", [root.size, root.min_size])


## A laptop's screen has no room for the smallest window at more than 110%: no larger size is offered.
func _small_screen() -> void:
	_app.screen_is = LAPTOP
	root.size = Vector2i(_app.SMALLEST)
	check(_app.text_sizes() == [80, 90, 100, 110], "a small screen: the sizes there is room for", _app.text_sizes())
	await _plus()
	await _plus()
	check([_size(), _factor(), _notes()] == [110, 110, ["Text size 110%, the largest that fits this screen"]] and root.size.x <= LAPTOP.size.x and root.size.y <= LAPTOP.size.y, "and the keys end there", [_size(), _factor(), _notes(), root.size])
	_app.config.set_value("look", "text_size", 150)
	await _frames()
	check(_app.text_size() == 110 and _factor() == 110, "one that was chosen on a larger screen: as large as fits", [_app.text_size(), _factor()])
	await _minus()
	check(_size() == 100, "and minus goes on from what is seen", _size())
	_app.config.set_value("look", "text_size", "large")
	check(_app.text_size() == 100, "nonsense in the file is the normal size", _app.text_size())
	check(is_equal_approx(_app.scale_for(2.24, Vector2(1280, 726), 0.8), _app.scale_for(2.24, Vector2(1280, 726)) * 0.8), "smaller is smaller where the screen's own scale didn't fit either")
	await _reset()


## Chosen on a large screen, then the window is moved to the laptop's: every key makes it fit there, also plus, which finds
## nothing larger, and Ctrl+0 when 100% is what is saved.
func _moved_to_a_smaller_screen() -> void:
	for c: Array in [["plus", 150, _plus, 110, 150, "Text size 110%, the largest that fits this screen"], ["minus", 150, _minus, 100, 100, "Text size 100%"],
			["Ctrl+0", 150, _reset, 100, 100, "Text size 100%"], ["Ctrl+0 at 100%", 100, _reset, 100, 100, "Text size 100%"]]:
		_app.screen_is = FULL_HD
		_app.config.set_value("look", "text_size", c[1])
		root.size = Vector2i(1600, 950)
		root.position = Vector2i(200, 40)
		await _frames()
		_app.screen_is = LAPTOP
		await (c[2] as Callable).call()
		var least := Vector2i(_app.SMALLEST * float(c[3]) / 100.0)
		check([_factor(), _size(), _notes()] == [c[3], c[4], [c[5]]] and root.min_size == least, "moved to a smaller screen, %s: the size that fits there is used" % c[0], [_factor(), _size(), _notes(), root.min_size])
		check(LAPTOP.encloses(Rect2i(root.position, root.size)) and root.size.x >= least.x and root.size.y >= least.y, "%s: and the window is on it, whole" % c[0], [root.position, root.size])
	_app.screen_is = FULL_HD
	root.size = Vector2i(1200, 800)
	root.position = Vector2i(-300, 100)
	await _frames()
	await _plus()
	check([root.position, root.size] == [Vector2i(-300, 100), Vector2i(1200, 800)], "one that isn't too large stays where it was put", [root.position, root.size])
	await _reset()


func _started_again() -> void:
	_app.screen_is = FULL_HD
	await _plus()
	await _plus()
	await _close()
	root.content_scale_factor = 1.0
	root.min_size = Vector2i.ZERO
	root.size = Vector2i(1280, 800)
	check(int(Config.new().get_value("look", "text_size")) == 120, "it is in the launcher's settings file")
	await _open(FULL_HD)
	check(_factor() == 120 and _app.text_size() == 120, "started again: the same size", [_factor(), _app.text_size()])
	await _reset()
