extends SceneTree
## Nothing a player needs is cut through at the lower edge or shortened away in the smallest window, 960x620.
##   -s res://tests/small_window_test.gd -- --scratch=<dir> ...   (launcher/tools/check.py gives the folders)

const Details := preload("res://scripts/ui/model_details.gd")



## The pack on the card is the player's own choice, and another one's version is shown: the most buttons a card can have.
class Chosen extends "res://scripts/core/model_choices.gd":
	func _init() -> void:
		super(null, null)

	func chosen(_tab: String, _key: String) -> String:
		return "p"

	func is_disabled(_id: String, _ck: String) -> bool:
		return false

	func pbr_family(_id: String, fam: String) -> String:
		return fam

	func model_pbr(_id: String, _name: String, _is_item := false) -> bool:
		return true


var main: Control
var passed := 0
var failed := 0


func _initialize() -> void:
	_run()


func check(ok: bool, what: String, got: Variant = null) -> void:
	passed += int(ok)
	failed += int(not ok)
	print("%s  %s%s" % ["ok  " if ok else "FAIL", what, "" if ok or got == null else "  " + str(got)])


func _frames(n := 12) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _frames()
	while main.dialog_open():
		main.close_dialog()
		await _frames()
	var dir: String = main.saves.zenith_dir()
	DirAccess.make_dir_recursive_absolute(dir)
	for name: String in ["Short", "A megabase with a name that is far too long for one line of any card there is"]:
		_save(dir.path_join(name + ".zip"))
	for high: int in [int(main.SMALLEST.y), 1000]:
		root.size = Vector2i(int(main.SMALLEST.x) if high < 1000 else 1600, high)
		await _worlds(high == 1000)
		await _report(high == 1000)
	root.size = Vector2i(main.SMALLEST)
	await _addons()
	await _backups()
	await _caption()
	print("%d passed, %d failed" % [passed, failed])
	main.queue_free()
	await _frames()
	quit(1 if failed > 0 else 0)


## A save as small as one can be. What isn't a whole zip is left out for a while: it may be being written.
static func _save(path: String, holds := "x") -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var z := ZIPPacker.new()
	z.open(path)
	z.start_file("world/level.dat0")
	z.write_file(holds.to_utf8_buffer())
	z.close_file()
	z.close()


func _worlds(roomy: bool) -> void:
	main.open_page("worlds")
	var page: Control = main._pages["worlds"][0]
	for save: Dictionary in main.saves.list():
		page._show_save(save["path"])
		await _frames()
		var last := page._side.find_children("*", "Button", true, false)[-1] as Control
		check(last.get_global_rect().end.y <= page._side.get_global_rect().end.y + 0.5, "a world's last buttons are whole, %d high" % root.size.y, [save["name"], last.get_global_rect(), page._side.get_global_rect()])
		check(page._side.picture.custom_minimum_size.y >= page._side.PICTURE_LOW and (not roomy or page._side.picture.custom_minimum_size.y == page._side.PICTURE_HIGH), "its picture gives the room for them", page._side.picture.custom_minimum_size)


func _report(roomy: bool) -> void:
	main.open_page("report")
	await _frames()
	var page: Control = main._pages["report"][0]
	var last := (page._addons as Control).get_global_rect()
	check(last.end.y <= page._scroll.get_global_rect().end.y, "the add-ons' field is whole, %d high" % root.size.y, [last, page._scroll.get_global_rect()])
	check(page._what.size.y >= 40.0 and (not roomy or page._what.custom_minimum_size.y == page.BOXES_HIGH[0]), "and there is room to write", page._what.size)


## An add-on with a very long name and author: its card stays inside the page, with Uninstall whole.
func _addons() -> void:
	var dir: String = main.saves.zenith_dir().get_base_dir().path_join("addons/long")
	DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(dir.path_join("addon.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"id": "long", "name": "An add-on with a name that goes on and on and on for many more words than any card has room for",
		"version": "1.0.0", "author": "Somebodywithoutanyspaceinthenameatallwhogoesonandonandonandonandon", "entry": "main.gd", "api": 1}))
	f.close()
	main.open_page("addons")
	await _frames()
	var page: Control = main._pages["addons"][0]
	var found := page.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return str(b.get_meta("focus_key", "")) == "long/uninstall")
	var button := found[0] as Button if found.size() == 1 else null
	var frame := page.get_global_rect().intersection(root.get_visible_rect())
	check(button != null and button.is_visible_in_tree() and button.get_global_rect().end.x <= frame.end.x + 0.5 and button.get_global_rect().position.x >= frame.position.x, \
		"a long add-on's Uninstall is inside the window", [button.get_global_rect() if button != null else null, frame, root.get_visible_rect()])


## Many backups of a save with a long name: the question is still smaller than the window.
func _backups() -> void:
	main.open_page("worlds")
	var page: Control = main._pages["worlds"][0]
	for i in 9:
		_save(main.saves.backups_dir().path_join("Base 2026-01-0%d 10-00.zip" % (i + 1)))
	page._forms.show_backups({"path": "x/Base.zip", "title": "A base with a name that goes on and on ".repeat(5)})
	await _frames()
	var shade := main._dialogs.get_child(-1) as Control
	var box := shade.get_child(0).get_child(0) as Control
	check(shade.get_global_rect().encloses(box.get_global_rect()) and box.size.x <= 720.0, "the backups of a save with a long name fit in it", box.get_global_rect())
	main.close_dialog()
	await _frames()


func _caption() -> void:
	var d := Details.new()
	var viewer: Control = (load("res://scripts/pages/model_viewer.gd") as GDScript).new()
	viewer.set("app", main)
	viewer.set("choices", Chosen.new())
	d.start(viewer)
	root.add_child(d)
	d.size = Vector2(440, 400)
	d._under.text = "\u00a9 David (Vasillo) \u00b7 used with permission. It can look a little different in Zenith. Drag to turn, wheel to zoom."
	await _frames()
	check(d._under.get_line_count() == 2 and d._under.get_visible_line_count() == 2, "the line under a model goes on in a second one", [d._under.get_line_count(), d._under.size])
	d.tab = "models"
	d.key = "pump"
	for name: String in ["Wube3DP (Adapted)", "Placeholders"]:
		var card := d._card({"id": "p", "name": name, "problem": "", "on": true}, "p")
		d._cards.add_child(card)
		await _frames()
		var label := card.find_children("*", "Label", true, false)[0] as Label
		check(label.text == name and label.get_line_count() == 1 and card.get_combined_minimum_size().x <= 428.0, "a pack's name is whole on its card, and the card fits", [label.get_line_count(), card.get_combined_minimum_size()])
	d.free()
	viewer.free()
