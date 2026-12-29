extends SceneTree
## The cards of the launcher's lists: ui/item.gd, one node for each, and ui/rows.gd, which draws those of a list of thousands.
##   -s res://tests/cards_test.gd   (launcher/tools/check.py)

const Ui := preload("res://scripts/ui/ui.gd")
const Item := preload("res://scripts/ui/item.gd")
const Rows := preload("res://scripts/ui/rows.gd")
const Raised := preload("res://scripts/ui/raised.gd")

const LONG := "The factory at the northern shore that was started long before the others and never finished"

var passed := 0
var failed := 0


func _initialize() -> void:
	_run()


func check(ok: bool, what: String, got: Variant = "") -> void:
	passed += int(ok)
	failed += int(not ok)
	if not ok:
		print("FAIL  %s   %s" % [what, got])


func _run() -> void:
	root.theme = Ui.theme("")
	root.content_scale_factor = 1.0
	root.size = Vector2i(960, 620)
	await items()
	await rows()
	await page_lists()
	Ui.release()
	print("%d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


## The list of a page: its cards end where the page does, and nothing moves when the scroll bar comes.
func page_lists() -> void:
	var page := Ui.column()
	page.size = Vector2(500, 300)
	root.add_child(page)
	var made := Ui.page_list()
	page.add_child(made[0])
	var cards: Array = []
	for i in 12:
		cards.append(Ui.panel("card_selected" if i == 0 else "card", Ui.title("Card %d" % i)))
	(made[1] as Control).add_child(cards[0])
	for i in 4:
		await process_frame
	var bar := (made[0] as ScrollContainer).get_v_scroll_bar()
	var alone: Rect2 = cards[0].get_global_rect()
	check(not bar.visible and alone.end.x == 500, "without a scroll bar the cards end where the page does", alone)
	for c: Control in cards.slice(1):
		(made[1] as Control).add_child(c)
	for i in 4:
		await process_frame
	check(bar.visible and cards[0].get_global_rect() == alone, "and with one too: nothing moves when it comes", [bar.visible, cards[0].get_global_rect()])
	check(bar.get_global_rect().position.x >= 504 and bar.get_global_rect().end.x <= 500 + Ui.BESIDE, "it stands beside them", bar.get_global_rect())
	page.size.x = 400
	for i in 4:
		await process_frame
	check(cards[0].get_global_rect().end.x == 400, "in a smaller window as well", cards[0].get_global_rect())
	var look: StyleBox = cards[0].get_theme_stylebox("panel")
	check(look.get_margin(SIDE_LEFT) - Raised.bar_in(Rect2(0, 0, 100, 60)).end.x >= 6, "the bar of a chosen card isn't against its text", look.get_margin(SIDE_LEFT))
	page.queue_free()
	await process_frame


func _inside(card: Control, what: Control) -> bool:
	return card.get_global_rect().encloses(what.get_global_rect())


func items() -> void:
	var list := Ui.column([], 7)
	list.size = Vector2(278, 600)
	root.add_child(list)
	var pressed_on: Array[String] = []
	var short := Item.new("Zenith 0.3.3", "Release, 12 Jan 2026", func() -> void: pressed_on.append("short"), "A tip")
	var long := Item.new(LONG, LONG)
	var only := Item.new("Only a name")
	var film := Item.new("A film", "Video")
	film.picture(null)
	var wrapped := Item.new("Found", LONG)
	wrapped.wrap(3)
	short.kind("versions")
	short.word("Installed", Ui.GOOD)
	long.beside(Ui.badge("New", Ui.ACCENT))
	for i: Item in [short, long, only, film, wrapped]:
		i.toggle_mode = true
		list.add_child(i)
	for i in 3:
		await process_frame
	for i: Item in [short, long, only, film, wrapped]:
		check(_inside(i, i.title) and (i.under == null or _inside(i, i.under)), "what is written on a card stays on it", [i.title.text.left(12), i.size, i.title.get_global_rect()])
		check(i.size.x == 278, "a long name doesn't widen it", i.size)
	check(short.title.get_visible_line_count() == 1 and long.title.get_visible_line_count() == 2, "a name takes two lines at most", long.title.get_visible_line_count())
	check(long.size.y > short.size.y and only.size.y < short.size.y and film.size.y > short.size.y + 90, "each is as high as what is on it", [short.size.y, long.size.y, only.size.y, film.size.y])
	var over := film.title.get_parent().get_child(0) as TextureRect
	check(over.size.x == film.title.size.x and over.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_COVERED,
		"a film's picture is as wide as its title and fills its place", [over.size, film.title.size])
	check(short.size.y >= 40 and short.size.y <= 56, "and a plain one isn't higher than it was: as many fit as before", short.size.y)
	check(wrapped.under.get_visible_line_count() >= 2 and _inside(wrapped, wrapped.under), "the smaller print may take more lines", wrapped.under.get_visible_line_count())
	check(short.accessibility_name == "Zenith 0.3.3, Release, 12 Jan 2026" and short.tooltip_text == "A tip", "a screen reader says all of it", short.accessibility_name)
	short.pressed.emit()
	check(pressed_on.size() == 1, "a press does what it is for")
	var word := short.under.get_parent().get_child(-1) as Label
	check(word.text == "Installed" and word.get_theme_color("font_color") == Ui.GOOD, "a word of its own at the end")
	var before := short.title.global_position
	short.set_pressed_no_signal(true)
	short.notification(CanvasItem.NOTIFICATION_DRAW)
	check(short.title.get_theme_color("font_color") == Ui.ON_MARK and short.under.get_theme_color("font_color") == Ui.ON_MARK and word.get_theme_color("font_color") == Ui.ON_MARK,
		"everything on a chosen card is in the colour for it")
	await process_frame
	check(short.title.global_position == before, "and stays where it was")
	short.set_pressed_no_signal(false)
	short.notification(CanvasItem.NOTIFICATION_DRAW)
	check(short.title.get_theme_color("font_color") == Ui.TEXT and word.get_theme_color("font_color") == Ui.GOOD, "and back")
	list.queue_free()
	await process_frame


func _looks(cards: Rows) -> Array:
	return cards.drawn().slice(1).map(func(d: Array) -> String: return str((cards.get("_looks") as Dictionary).find_key(d[0])))


func rows() -> void:
	var list := ItemList.new()
	list.size = Vector2(246, 400)
	list.select_mode = ItemList.SELECT_MULTI
	root.add_child(list)
	var cards := Rows.new(list)
	check(cards.drawn().size() == 1, "an empty list is only its ground")
	for i in 5000:
		list.add_item("Row %d" % i)
	for i in 3:
		await process_frame
	var high := list.get_item_rect(0).size.y
	check(cards.drawn().size() <= 400 / high + 4, "of thousands only those in sight are drawn", cards.drawn().size())
	check(list.get_child_count() == 0, "no row is a node", list.get_child_count())
	var from := Time.get_ticks_usec()
	for i in 100:
		cards.drawn()
	check(Time.get_ticks_usec() - from < 100000, "a frame's worth is quick", "%.2f ms" % ((Time.get_ticks_usec() - from) / 100000.0))
	list.select(1, false)
	list.select(3, false)
	cards.off = {2: true, 3: true}
	check(_looks(cards).slice(0, 5) == ["rest", "chosen", "off", "chosen", "rest"], "chosen and switched off have their own looks, chosen first", _looks(cards).slice(0, 5))
	var one: Rect2 = cards.drawn()[1][1]
	var two: Rect2 = cards.drawn()[2][1]
	check(two.position.y - one.end.y == Rows.GAP, "a gap between two", two.position.y - one.end.y)
	var bar := list.get_v_scroll_bar()
	check(one.position.x >= 4 and one.end.x <= bar.position.x - 2 and one.end.x >= bar.position.x - 8, "beside the scroll bar, not under it", [one, bar.position])
	check(list.get_item_rect(0).end.x <= one.end.x - 6, "a long name ends before its card does", [list.get_item_rect(0), one])
	list.get_v_scroll_bar().value = high * 2500
	for i in 2:
		await process_frame
	var first: Rect2 = cards.drawn()[1][1]
	check(first.position.y <= 0 and first.end.y >= -high and cards.drawn().size() <= 400 / high + 4, "they go with the list", first)
	var icon := ImageTexture.create_from_image(Image.create_empty(40, 40, false, Image.FORMAT_RGBA8))
	for turn in 2:  # only the first row has a picture, then all but the first
		list.clear()
		for i in 1500:
			list.add_item("Row %d" % i, icon if (i == 0) == (turn == 0) else null)
		for at: float in [0.0, 1000.0, 20000.0]:
			await process_frame
			bar.value = at
			await process_frame
			var in_sight: Array = range(1500).filter(func(i: int) -> bool: return list.get_item_rect(i).end.y > bar.value and list.get_item_rect(i).position.y < bar.value + 400.0)
			var tops := in_sight.map(func(i: int) -> float: return list.get_item_rect(i).position.y - bar.value + Rows.GAP * 0.5)
			var shown := cards.drawn().slice(1).map(func(d: Array) -> float: return (d[1] as Rect2).position.y)
			check(in_sight.size() > 5 and shown == tops, "every row in sight has its card when some are higher than others, at %d" % at, [shown, tops])
	list.clear()
	list.add_item(LONG)
	for i in 3:
		await process_frame
	one = cards.drawn()[1][1]
	check(not bar.visible and one.position.x == list.size.x - one.end.x and list.get_item_rect(0).end.x <= one.end.x - 4, "without a scroll bar they are as wide as the list", [one, list.get_item_rect(0)])
	list.clear()
	check(cards.drawn().size() == 1, "and go when it is emptied")
	list.queue_free()
	await process_frame
