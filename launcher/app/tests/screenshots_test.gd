extends SceneTree
## The Screenshots page in the real window: finding the player's screenshots and recordings, their small pictures, the
## large one, playing a recording, deleting. Every file is made here, the videos as the Cinematic camera add-on lays them
## out (its avi_writer.gd). Drawn nowhere and offline.
##   -s res://tests/screenshots_test.gd -- --scratch=<dir> ...   (launcher/tools/check.py gives the folders)

const Args := preload("res://scripts/core/args.gd")
const Paths := preload("res://scripts/core/paths.gd")
const Content := preload("res://scripts/core/content.gd")

const SECTION := "addon_cinematic_camera"
const WORLD := "First steps"

var _passed := 0
var _failed := 0
var _scratch := ""
var _user := ""
var _shots := ""
var _films := ""
var _view: SubViewport
var _app: Control
var _page: Control
var Captures: GDScript
var Recording: GDScript
var Picture: GDScript


func check(ok: bool, what: String, more: Variant = "") -> void:
	_passed += int(ok)
	_failed += int(not ok)
	print("ok    " + what if ok else "FAIL  %s  %s" % [what, more])


func same(what: String, got: Variant, wanted: Variant) -> void:
	check(got == wanted, what, "%s, not %s" % [got, wanted])


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_scratch = Args.value("--scratch=").replace("\\", "/")
	for path: String in [Paths.config_file(), Paths.zenith_user_dir(), Paths.cache_dir(), Paths.pictures_dir()]:
		if _scratch == "" or not path.begins_with(_scratch):
			print("FAIL  give --scratch, and the other folders inside it: ", path)
			quit(1)
			return
	OS.set_environment("ZENITH_NO_FACTORIO", "1")
	Content.trash_to = _scratch.path_join("bin")
	_user = Paths.zenith_user_dir()
	_shots = Paths.pictures_dir().path_join("Zenith")
	_films = _user.path_join("addons-data/cinematic-camera/recordings")
	_write(Paths.config_file(), "[network]\n\nmode=\"manual\"\n")
	_write(_user.path_join("settings.cfg"), "[meta]\n\naddons_off_by_default=true\n")
	_view = SubViewport.new()
	_view.size = Vector2i(960, 620)
	root.add_child(_view)
	_app = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	_view.add_child(_app)
	await _frames(6)
	(_app.game.get_child(0) as Timer).stop()
	for f: String in ["core/captures.gd", "core/recording.gd", "core/picture.gd", "ui/card_grid.gd", "ui/capture_view.gd", "pages/screenshots.gd"]:
		check(not ResourceLoader.has_cached("res://scripts/" + f), "%s isn't loaded before the page is opened" % f)
	Captures = load("res://scripts/core/captures.gd")
	Recording = load("res://scripts/core/recording.gd")
	Picture = load("res://scripts/core/picture.gd")
	await _nothing()
	_pictures()
	_videos()
	_finding()
	_links()
	await _open_page()
	await _keyboard()
	await _tabs()
	await _new_files()
	await _playing()
	await _deleting()
	await _many()
	await _page.quiet()
	print("%d passed, %d failed" % [_passed, _failed])
	_app.queue_free()
	await _frames(3)
	quit(1 if _failed > 0 else 0)


func _frames(n := 6) -> void:
	for i in n:
		await process_frame


func _until(what: Callable, most := 5000) -> bool:
	var end := Time.get_ticks_msec() + most
	while not what.call():
		if Time.get_ticks_msec() > end:
			return false
		await process_frame
	return true


func _key(k: Key) -> void:
	for down: bool in [true, false]:
		var e := InputEventKey.new()
		e.keycode = k
		e.physical_keycode = k
		e.pressed = down
		_view.push_input(e)
	await _frames(4)


func _focus() -> Control:
	return _view.gui_get_focus_owner()


# --- making files ----------------------------------------------------------------------------------------------------

static func _write(path: String, what: Variant) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(what if what is PackedByteArray else str(what).to_utf8_buffer())
	f.close()


## A grey as light as `n`, so that a frame can be told from the next.
static func _img(n: int, wide := 64, high := 36) -> Image:
	var img := Image.create(wide, high, false, Image.FORMAT_RGB8)
	img.fill(Color8(n, n, n))
	return img


static func _grey(img: Image) -> int:
	return roundi(img.get_pixel(img.get_width() / 2, img.get_height() / 2).r8) if img != null else -1


func _is_grey(img: Image, n: int) -> bool:
	return absi(_grey(img) - n) <= 3


func _shot(name: String, n := 100, wide := 64, high := 36, dir := _shots) -> String:
	_write(dir.path_join(name), _img(n, wide, high).save_png_to_buffer())
	return dir.path_join(name)


static func _u32(b: PackedByteArray, at: int, v: int) -> void:
	b.encode_u32(at, v)


static func _name(b: PackedByteArray, at: int, four: String) -> void:
	for i in 4:
		b[at + i] = four.unicode_at(i)


## avi_writer.gd and Zenith's CinematicCameraNative. `done` false: as it is on the disk while it is recorded.
static func _avi(frames: Array, fps := 30, done := true, wide := 64, high := 36) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(224)
	for t: Array in [[0, "RIFF"], [8, "AVI "], [12, "LIST"], [20, "hdrl"], [24, "avih"], [88, "LIST"], [96, "strl"], [100, "strh"], [108, "vids"],
			[112, "MJPG"], [164, "strf"], [188, "MJPG"], [212, "LIST"], [220, "movi"]]:
		_name(b, t[0], t[1])
	for t: Array in [[16, 192], [28, 56], [32, 1000000 / fps], [44, 0x10], [56, 1], [64, wide], [68, high], [92, 116], [104, 56], [128, 1], [132, fps],
			[148, 0xFFFFFFFF], [168, 40], [172, 40], [176, wide], [180, high], [192, wide * high * 3]]:
		_u32(b, t[0], t[1])
	b.encode_u16(160, wide)
	b.encode_u16(162, high)
	b.encode_u16(184, 1)
	b.encode_u16(186, 24)
	var index := PackedByteArray()
	var biggest := 0
	for jpg: PackedByteArray in frames:
		var e := PackedByteArray()
		e.resize(16)
		_name(e, 0, "00dc")
		_u32(e, 4, 0x10)
		_u32(e, 8, b.size() - 220)
		_u32(e, 12, jpg.size())
		index.append_array(e)
		biggest = maxi(biggest, jpg.size())
		var head := PackedByteArray()
		head.resize(8)
		_name(head, 0, "00dc")
		_u32(head, 4, jpg.size())
		b.append_array(head)
		b.append_array(jpg)
		if jpg.size() % 2 == 1:
			b.append(0)
	if not done:
		return b
	_u32(b, 216, b.size() - 220)
	_u32(b, 48, frames.size())
	_u32(b, 60, biggest + 8)
	_u32(b, 140, frames.size())
	_u32(b, 144, biggest + 8)
	var idx := PackedByteArray()
	idx.resize(8)
	_name(idx, 0, "idx1")
	_u32(idx, 4, index.size())
	b.append_array(idx)
	b.append_array(index)
	_u32(b, 4, b.size() - 8)
	return b


static func _jpgs(greys: Array, wide := 64, high := 36) -> Array:
	return greys.map(func(n: int) -> PackedByteArray: return _img(n, wide, high).save_jpg_to_buffer(0.9))


func _film(stamp: String, files: Dictionary, world := WORLD, dir := _films) -> String:
	var path := dir.path_join(world).path_join(stamp)
	for f: String in files:
		_write(path.path_join(f), files[f])
	return path


func _open(path: String) -> RefCounted:
	return Recording.open(path, Recording.files_of(DirAccess.get_files_at(path)))


func _list() -> Array:
	return Captures.list(Captures.folders(_app.zenith))


func _paths(all: Array) -> Array:
	return all.map(func(i: Dictionary) -> String: return i["path"])


# --- the tests -------------------------------------------------------------------------------------------------------

## Neither folder is there, and nothing is made in the player's.
func _nothing() -> void:
	same("folders that aren't there hold nothing", _list(), [])
	var from := Time.get_ticks_msec()
	_app.open_page("screenshots")
	check(Time.get_ticks_msec() - from < 1000, "the page opens", Time.get_ticks_msec() - from)
	_page = _app._pages["screenshots"][0]
	_page.open_outside = func(path: String) -> void: _page.set_meta("opened", path)
	await _page.quiet()
	await _frames()
	var words := " ".join(_page._nothing.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text))
	check(_page._nothing.visible and not _page._right.visible and words.contains("F12") and words.contains("Ctrl+Shift+F8"), "it says how to make one", words)
	check(words.contains("isn't installed") and not _page._nothing.find_children("*", "Button", true, false).is_empty(), "and that the add-on isn't there, with the way to it", words)
	check(_page._folders.all(func(b: Button) -> bool: return b.disabled), "no folder can be opened that isn't there")
	check(not DirAccess.dir_exists_absolute(_shots) and not DirAccess.dir_exists_absolute(_films), "none was made")
	_write(_user.path_join("addons/cinematic-camera/addon.json"), JSON.stringify({"id": "cinematic-camera", "name": "Cinematic camera", "version": "0.3.4", "entry": "main.gd"}))
	_page._fill()
	words = " ".join(_page._nothing.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text))
	check(words.contains("switched off"), "or that it is off", words)
	_app.open_page("play")


func _pictures() -> void:
	var png := _img(90, 200, 100).save_png_to_buffer()
	var jpg := _img(90, 200, 100).save_jpg_to_buffer()
	for b: PackedByteArray in [png, jpg]:
		var img: Image = Picture.whole(b, Vector2i(50, 50))
		check(img != null and img.get_size() == Vector2i(50, 25) and _is_grey(img, 90), "a picture is made to fit, its shape kept", img)
		check(Picture.whole(b, Vector2i(4000, 4000)).get_size() == Vector2i(200, 100), "never larger than it is")
		for part: int in [0, 10, 33, b.size() / 2, b.size() - 8]:
			check(Picture.whole(b.slice(0, part), Vector2i(50, 50)) == null, "one cut off after %d bytes isn't shown" % part)
	var huge := png.duplicate()
	huge.encode_u32(16, 0xFFFFFF7F)
	_write(_scratch.path_join("work/huge.png"), huge)
	check(Picture.of_file(_scratch.path_join("work/huge.png"), Vector2i(50, 50)) == null, "nor one that says it is huge")
	check(Picture.of_file(_scratch.path_join("work/none.png"), Vector2i(50, 50)) == null, "nor one that isn't there")


func _videos() -> void:
	var greys: Array = range(10, 250, 20)
	var jpgs := _jpgs(greys)
	var odd: PackedByteArray = jpgs[1]
	jpgs[1] = odd.slice(0, 2) + PackedByteArray([0xFF, 0xFE, 0, 3, 65]) + odd.slice(2)  # one byte more or less: both kinds of length
	check(jpgs[0].size() % 2 != jpgs[1].size() % 2, "frames of odd and even length are tried")
	var whole := _avi(jpgs, 24)
	var r := _open(_film("2026-01-02_10-00-00", {"recording.avi": whole}))
	same("a video's frames, rate and size", [r.count, r.fps, r.pixels, r.seconds()], [12, 24.0, Vector2i(64, 36), 0.5])
	check(range(12).all(func(i: int) -> bool: return _is_grey(r.frame(i, Vector2i(64, 64)), greys[i])), "each frame is the right one", range(12).map(func(i: int) -> int: return _grey(r.frame(i, Vector2i(64, 64)))))
	check(r.frame(12, Vector2i(9, 9)) == null and r.frame(-1, Vector2i(9, 9)) == null, "and none before or after")
	r = _open(_film("2026-01-02_11-00-00", {"recording.avi": _avi(jpgs.slice(0, 3)), "recording_2.avi": _avi(jpgs.slice(3, 5)), "recording_10.avi": _avi(jpgs.slice(5, 6)), "recording_3.avi": "no video"}))
	same("several parts are one recording, in order", [r.count, range(6).all(func(i: int) -> bool: return _is_grey(r.frame(i, Vector2i(64, 64)), greys[i]))], [6, true])
	same("and each frame's part is known", [r.file_of(2).get_file(), r.file_of(3).get_file(), r.file_of(5).get_file()], ["recording.avi", "recording_2.avi", "recording_10.avi"])
	var dir := _scratch.path_join("work/avi")
	var tried := 0
	var open := func(b: PackedByteArray) -> RefCounted:
		tried += 1
		return _open(_film("%d" % tried, {"recording.avi": b}, "bad", dir))
	r = open.call(_avi(jpgs, 30, false))
	same("one without an index, after a crash, has them all", [r.count, _is_grey(r.frame(11, Vector2i(64, 64)), greys[11])], [12, true])
	r = open.call(_avi(jpgs, 30, false).slice(0, -20))
	same("cut off in the middle of a frame, it has those before", [r.count, _is_grey(r.frame(10, Vector2i(64, 64)), greys[10])], [11, true])
	r = open.call(whole.slice(0, whole.size() / 2))
	check(r.count > 2 and r.count < 12 and r.frame(r.count - 1, Vector2i(9, 9)) != null, "and with an index that is gone", r.count)
	var no_end := whole.duplicate()
	_u32(no_end, whole.size() - 12 * 16 - 4, 0x7FFFFFFF)
	same("an index that says it is longer than the file", open.call(no_end).count, 12)
	var wild := whole.duplicate()
	for i in 12:
		_u32(wild, whole.size() - 16 * (12 - i) + 8, 0xFFFFFF00 + i)
	same("an index that leads out of the file isn't followed", open.call(wild).count, 12)
	var off := whole.duplicate()
	for i in 12:
		_u32(off, whole.size() - 16 * (12 - i) + 8, 40 + i)
	r = open.call(off)
	same("nor one that leads between the frames", [r.count, _is_grey(r.frame(3, Vector2i(64, 64)), greys[3])], [12, true])
	for v: int in [0, 5, 0x7FFFFFFF, 0xFFFFFFFF]:
		var lie := whole.duplicate()
		_u32(lie, 216, v)
		_u32(lie, 48, v)
		_u32(lie, 128, v)
		_u32(lie, 140, v)
		r = open.call(lie)
		check(r.count == 12 and r.fps >= 1.0 and r.fps <= 240.0, "sizes and counts of %d in its head" % v, [r.count, r.fps])
	for v: int in [0, 0x7FFFFFFF, 0xFFFFFFFF]:
		var lie := _avi(jpgs, 30, false)
		_u32(lie, 228, v)
		same("a frame that says it is %d long" % v, open.call(lie).count, 0)
		check(open.call(lie).frame(0, Vector2i(9, 9)) == null, "and isn't read")
	var from := Time.get_ticks_msec()
	var tiny := PackedByteArray()
	tiny.resize(9)
	var many: Array = []
	many.resize(20000)
	many.fill(tiny)
	r = open.call(_avi(many, 30, false))
	check(r.count == 20000 and r.frame(7, Vector2i(9, 9)) == null and Time.get_ticks_msec() - from < 5000, "many frames with nothing in them", [r.count, Time.get_ticks_msec() - from])
	for b: PackedByteArray in [PackedByteArray(), whole.slice(0, 100), whole.slice(0, 224), "RIFF".to_ascii_buffer()]:
		same("%d bytes of a video" % b.size(), open.call(b).count, 0)

	var stills := {}
	for i in 5:
		stills["frame_%06d.%s" % [i + 8, "png" if i < 4 else "jpg"]] = _img(greys[i]).save_png_to_buffer() if i < 4 else jpgs[4]
	r = _open(_film("2026-01-02_12-00-00", stills))
	same("numbered pictures are a recording too", [r.count, r.pixels, range(5).all(func(i: int) -> bool: return _is_grey(r.frame(i, Vector2i(64, 64)), greys[i]))], [5, Vector2i(64, 36), true])
	check(r.fps == 30.0 and r.bytes > 0, "at a rate that can be watched", r.fps)


func _finding() -> void:
	for i in 12:
		_shot("zenith-%d.png" % (i + 1), 10 + i * 20)
	_shot("holiday.png")
	_write(_shots.path_join("notes.txt"), "x")
	_write(_shots.path_join("folder/zenith-99.png"), "x")
	var old := _shot("zenith-1.png", 60, 64, 36, _user.path_join("screenshots"))
	_film("empty", {"notes.txt": "x"})
	var all := _list()
	var films := all.filter(func(i: Dictionary) -> bool: return i["kind"] == "recording")
	same("the pictures of both folders, and nothing else", all.size() - films.size(), 14)
	check(_paths(all).has(old), "those of older Zeniths too")
	same("the recordings, without a folder that holds none", films.map(func(i: Dictionary) -> String: return i["name"]), ["2026-01-02_12-00-00", "2026-01-02_11-00-00", "2026-01-02_10-00-00"])
	same("with their world", films[0]["world"], WORLD)
	var bias := int(Time.get_time_zone_from_system()["bias"]) * 60
	same("made when their folder says, by the player's clock", int(films[0]["modified"]) + bias, Time.get_unix_time_from_datetime_string("2026-01-02T12:00:00"))
	check(range(all.size() - 1).all(func(i: int) -> bool: return int(all[i]["modified"]) >= int(all[i + 1]["modified"])), "the newest first")

	var other := _scratch.path_join("work/elsewhere")
	_shot("zenith-5.png", 50, 64, 36, other)
	_shot("private.png", 50, 64, 36, other)
	_film("2026-01-03_10-00-00", {"recording.avi": _avi(_jpgs([50]))}, "Other", other)
	var theirs: Array = [_film("Shot 1", {"frame_0001.png": _img(50, 64, 36).save_png_to_buffer(), "frame_0002.png": _img(60, 64, 36).save_png_to_buffer()}, "Blender", other),
		_film("holiday", {"recording.avi": _avi(_jpgs([50]))}, "Camera", other)]
	_app.zenith.set_value(SECTION, "screenshot_folder", other.replace("/", "\\") if OS.get_name() == "Windows" else other)
	_app.zenith.set_value(SECTION, "rec_folder", " " + other + "/ ")
	var paths := _paths(_list())
	check(paths.has(other + "/zenith-5.png") and paths.has(other + "/Other/2026-01-03_10-00-00") and paths.size() == all.size() + 2, "folders set in the add-on are looked in besides", paths.size() - all.size())
	check(not paths.has(other + "/private.png"), "there only what Zenith named is Zenith's")
	check(not paths.has(theirs[0]) and not paths.has(theirs[1]), "nor are another program's numbered pictures or films a recording", paths)
	for path: String in theirs:
		var item := {"kind": "recording", "path": path, "files": Recording.files_of(DirAccess.get_files_at(path))}
		item["stamp"] = Captures._stamp(path, item["files"])
		check(str(Captures.trash(item, false)).contains("name") and DirAccess.get_files_at(path).size() == item["files"].size(), "and Delete doesn't take them")
	var renamed := _film("my best one", {"recording.avi": _avi(_jpgs([50]))})
	check(_paths(_list()).has(renamed), "in Zenith's own folder a renamed one still is one")
	DirAccess.remove_absolute(renamed.path_join("recording.avi"))
	DirAccess.remove_absolute(renamed)
	var where: Dictionary = Captures.folders(_app.zenith)
	same("new ones go there", [Captures.folder_now("screenshot", where), Captures.folder_now("recording", where)], [other, other])
	for said: String in ["user://mine", "mine", "./mine/"]:
		_app.zenith.set_value(SECTION, "screenshot_folder", said)
		same("%s is in Zenith's folder" % said, Captures.folders(_app.zenith)["set"], _user.path_join("mine"))
	_app.zenith.set_value(SECTION, "screenshot_folder", _shots.to_upper() if OS.get_name() == "Windows" else _shots)
	_app.zenith.set_value(SECTION, "rec_folder", _films)
	same("one that is Zenith's own isn't looked in twice", _paths(_list()), _paths(all))
	_app.zenith.set_value(SECTION, "rec_folder", _scratch.path_join("work/gone"))
	same("one that isn't there is no trouble", _paths(_list()), _paths(all))
	_app.zenith.reset_value(SECTION, "screenshot_folder")
	_app.zenith.reset_value(SECTION, "rec_folder")


## A junction, which Windows lets anybody make; elsewhere a symbolic link.
static func _link(at: String, to: String) -> void:
	if OS.get_name() == "Windows":
		OS.execute("cmd.exe", ["/c", "mklink", "/J", at.replace("/", "\\"), to.replace("/", "\\")])
	else:
		DirAccess.open(at.get_base_dir()).create_link(to, at)


func _links() -> void:
	var outside := _scratch.path_join("work/outside")
	_film("2026-01-04_10-00-00", {"recording.avi": _avi(_jpgs([50]))}, "Out", outside)
	var before := _paths(_list())
	for pair: Array in [[_films.path_join("Link"), outside.path_join("Out")], [_films.path_join(WORLD).path_join("2026-01-04_10-00-00"), outside.path_join("Out/2026-01-04_10-00-00")]]:
		_link(pair[0], pair[1])
		check(DirAccess.dir_exists_absolute(pair[0]), "a junction is there to try")
		same("it isn't followed", _paths(_list()), before)
		var item := {"kind": "recording", "path": pair[0], "files": PackedStringArray(["recording.avi"])}
		check(str(Captures.trash(item, false)).contains("link") and FileAccess.file_exists(outside.path_join("Out/2026-01-04_10-00-00/recording.avi")), "nor deleted")
		DirAccess.remove_absolute(pair[0])
	_link(_scratch.path_join("work/pictures"), _shots)
	same("Zenith's folder itself may be one, and what is in it is no link", Captures.list({"own": [_scratch.path_join("work/pictures")], "set": "", "recordings": []}).size(), 13)
	DirAccess.remove_absolute(_scratch.path_join("work/pictures"))


func _open_page() -> void:
	_app.open_page("screenshots")
	await _page.quiet()
	await _frames()
	same("the page has them all", [_page._items.size(), _page.subtitle], [17, "14 screenshots, 3 recordings"])
	check(_page._right.visible and _page._chosen == _page._items[0] and not _page._view.is_film(), "the newest is chosen")
	check(_page._view.shown == 0 and _page._view._picture.texture != null, "and shown")
	var cards: Dictionary = _page._grid._cards
	check(cards.size() >= 3 and cards.size() < 17, "only the cards in sight are there", cards.size())
	check(_page._looks.size() <= cards.size() and cards.values().all(func(c: Control) -> bool: return c.get_meta("picture").texture != null), "and only their pictures were made", _page._looks.size())
	check(cards.values().all(func(c: Control) -> bool: return c.get_global_rect().encloses(c.title.get_global_rect()) and c.get_global_rect().encloses(c.under.get_global_rect())), "what is written on a card stays on it")
	var first: Control = cards[0]
	check(first.under.text.contains("64 × 36") and first.under.text.contains("KB") and first.under.text.contains("Today"), "with its time and sizes", first.under.text)
	check(first.button_pressed and first.accessibility_name.begins_with("Screenshot"), "the chosen one is marked, and named", first.accessibility_name)
	var kept := DirAccess.get_files_at(Paths.cache_dir().path_join("captures"))
	check(kept.size() == _page._looks.size(), "small pictures are kept in the launcher's folder", kept.size())
	check(DirAccess.get_files_at(_shots).size() == 14 and DirAccess.get_files_at(_films.path_join(WORLD).path_join("2026-01-02_10-00-00")).size() == 1, "nothing is written to the player's")
	var body: Control = _app._body
	check(_page.get_combined_minimum_size().x <= body.size.x and _page.get_combined_minimum_size().y <= body.size.y, "it fits in the smallest window", [_page.get_combined_minimum_size(), body.size])
	check(_page._buttons.get_global_rect().end.y <= body.get_global_rect().end.y and _app._actions.get_global_rect().end.x <= 960 - 20, "with all of its buttons", [_page._buttons.get_global_rect(), _app._actions.get_global_rect()])
	_page._folders[0].pressed.emit()
	same("the folder opens", _page.get_meta("opened"), _shots)
	_page._buttons.get_child(0).pressed.emit()
	same("and the picture", _page.get_meta("opened"), _page._chosen["path"])


func _keyboard() -> void:
	var grid: Control = _page._grid
	grid.card(0).grab_focus()
	var across: int = grid._across
	await _key(KEY_DOWN)
	check(grid.chosen == across and _focus() == grid.card(across) and _page._chosen == _page._items[across], "the arrow keys choose", grid.chosen)
	await _key(KEY_END)
	check(grid.chosen == 16 and _focus() == grid.card(16) and grid.get_global_rect().grow(1).encloses(grid.card(16).get_global_rect()), "End goes to the last, in sight", [grid.chosen, grid.card(16)])
	check(grid._cards.size() < 17, "the others go")
	await _key(KEY_DOWN)
	check(grid.chosen == 16, "and no further")
	grid.card(16).grab_focus()
	await _key(KEY_PAGEUP)
	check(grid.chosen < 16 and _focus() == grid.card(grid.chosen), "Page Up", grid.chosen)
	await _key(KEY_HOME)
	check(grid.chosen == 0 and grid.scroll_vertical == 0, "Home")
	await _key(KEY_UP)
	check(_focus() != null and not grid.is_ancestor_of(_focus()), "over the first row it leads out", _focus())
	await _page.quiet()
	# Rest, mouse, chosen and keyboard look different: item.gd's boxes, which are the theme's.
	var looks := ["normal", "hover", "pressed", "focus"].map(func(s: String) -> StyleBox: return grid.card(0).get_theme_stylebox(s))
	check(looks.all(func(s: StyleBox) -> bool: return looks.count(s) == 1), "and all looks of a card differ")


func _tabs() -> void:
	_page._kinds[2].pressed.emit()
	await _page.quiet()
	await _frames()
	same("only recordings", _page._items.map(func(i: Dictionary) -> String: return i["kind"]), ["recording", "recording", "recording"])
	check(_page._view.is_film() and _page._view._bar.visible and _page._name.text == WORLD, "with a button to play", _page._name.text)
	var c: Control = _page._grid.card(2)
	check(c.accessibility_name.contains("Recording") and c.accessibility_name.contains("0:00 long") and not c.get_meta("picture").find_children("*", "Label", true, false).is_empty(), "marked with how long it is", c.accessibility_name)
	var bar: VScrollBar = _page._grid.get_v_scroll_bar()
	_page.show_kind("")
	await _frames()
	_page._grid.choose(2)
	await _frames()
	_page._grid.card(2).grab_focus()
	await _frames()
	_page._grid.fill(2, 0)
	await _page.quiet()
	_page._grid.choose(1)
	await _frames()
	check(not bar.visible, "no scroll bar for a list that is all in sight", [bar.max_value, bar.page, _page._grid._room.size, _page._grid._room.custom_minimum_size, _page._grid._size])
	_page._kinds[1].pressed.emit()
	await _page.quiet()
	check(_page._items.size() == 14 and not _page._view.is_film() and not _page._view._bar.visible, "only screenshots")
	_page._kinds[0].pressed.emit()
	_page._grid.choose(0)
	await _page.quiet()


func _new_files() -> void:
	var chosen: Dictionary = _page._chosen
	await create_timer(1.1).timeout  # the disk's clock counts in seconds
	var path := _shot("zenith-13.png", 200, 128, 72)
	root.focus_entered.emit()
	await _page.quiet()
	check(_page._items.size() == 18 and _page._items[0]["path"] == path, "a new one is there when the window comes back")
	check(_page._chosen == chosen, "what was chosen stays chosen")
	await create_timer(1.1).timeout
	var b := _img(220).save_png_to_buffer()
	_write(_shots.path_join("zenith-14.png"), b.slice(0, b.size() / 2))
	_app.open_page("play")
	root.focus_entered.emit()
	await _frames()
	check(not _page._listing, "nothing is read while another page is open")
	_app.open_page("screenshots")
	await _page.quiet()
	await _frames()
	var c: Control = _page._grid.card(0)
	check(_page._items.size() == 19 and c.get_meta("picture").texture == null and c.tooltip_text != "", "one that is half written says so")
	_page._grid.choose(0)
	await _page.quiet()
	check(_page._view.problem and _page._view._sorry.visible, "large too")
	_write(_shots.path_join("zenith-14.png"), b)
	root.focus_entered.emit()
	await _page.quiet()
	await _frames()
	check(not _page._view.problem and _page._grid.card(0).get_meta("picture").texture != null, "and shows once it is finished")


func _playing() -> void:
	var greys: Array = range(10, 250, 8)
	_film("2026-01-05_10-00-00", {"recording.avi": _avi(_jpgs(greys, 640, 360), 30, true, 640, 360)})
	_page.show_kind("recording")
	_page._reload()
	await _page.quiet()
	_page._grid.choose(0)
	await _page.quiet()
	var v: Control = _page._view
	check(v.shown == 0 and _is_grey(v.image, greys[0]) and not v.playing, "a recording waits at its first frame", v.shown)
	var wide: int = v._picture.texture.get_width()
	check(wide <= v._room().x + 1 and wide < 640, "made no larger than it is shown", wide)
	v._play.pressed.emit()
	var seen := {}
	var right := true
	while v.playing:
		seen[v.shown] = true
		right = right and (v.shown < 0 or _is_grey(v.image, greys[v.shown]))
		await process_frame
	check(seen.size() > 5 and right, "it plays, and shows what the slider says", seen.size())
	same("to its end", [v.shown, v._slider.value, v._time.text], [29, 29.0, "0:00 / 0:01"])
	v.play()
	await _until(func() -> bool: return v.shown > 0)
	check(v.playing and v.shown < 28, "and again from the start", v.shown)
	v.seek(20)
	await _until(func() -> bool: return v.shown >= 20)
	check(v.shown >= 20, "the slider leads anywhere")
	_app.open_page("play")
	check(not v.playing and v._jobs.is_empty() and not v.is_processing(), "it stops when another page is opened")
	_app.open_page("screenshots")
	await _page.quiet()
	for i: int in [3, 25, 11]:
		v._slider.value = i
	await _page.quiet()
	check(v.shown == 11 and _is_grey(v.image, greys[11]), "without playing it shows where the slider is", v.shown)
	v.play()
	_app.confirm("A question", "?")
	await _frames(3)
	check(not v.playing, "it stops for a dialog")
	_app.close_dialog()
	await _frames(3)
	v.play()
	check(v.playing, "and goes on when asked")
	_app.game._other = 1
	await _frames(3)
	v._say()
	check(not v.playing and v._play.disabled, "it stops when Zenith starts, and stays")
	v.toggle()
	check(not v.playing, "until Zenith is closed")
	_app.game._other = 0
	v._say()
	# A computer that is far too slow: half a second goes by in every frame.
	v.seek(0)
	await _page.quiet()
	v.play()
	v.set_process(false)
	var asked := {}
	for i in 8:
		if v.playing:
			v._process(0.2)
			check(v._jobs.size() <= 2, "never more than two frames are being made", v._jobs.size())
			for j: Array in v._jobs:
				asked[j[0]] = true
			await _until(func() -> bool: return v._jobs.all(func(j: Array) -> bool: return WorkerThreadPool.is_task_completed(j[1])))
	check(not v.playing and v.shown == 29 and asked.size() < 15, "it is at the end in time, and frames that would come too late are left out", [v.shown, asked.keys()])
	await _page.quiet()


func _deleting() -> void:
	_page.show_kind("")
	await _page.quiet()
	var count: int = _page._items.size()
	var path := _shots.path_join("zenith-3.png")
	_page._grid.choose(_paths(_page._items).find(path))
	await _page.quiet()
	var at: int = _page._grid.chosen
	var del := _page._buttons.get_child(-1) as Button
	del.pressed.emit()
	await _frames(3)
	var said := " ".join(_app._dialogs.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text))
	check(_app.dialog_open() and said.contains("zenith-3.png") and FileAccess.file_exists(path), "it asks first, with the file's name", said)
	_app.close_dialog()
	await _frames(3)
	check(FileAccess.file_exists(path), "Cancel leaves it")
	del.pressed.emit()
	await _frames(3)
	_shot("zenith-3.png", 200, 80, 45)  # Zenith takes another one while the question is open
	await _press_delete()
	check(FileAccess.file_exists(path) and Picture.size_of(path) == Vector2i(80, 45), "a new one that has taken the name isn't the one that was asked about")
	_page._grid.choose(_paths(_page._items).find(path))
	await _page.quiet()
	at = _page._grid.chosen
	del.pressed.emit()
	await _frames(3)
	await _press_delete(false)
	del.pressed.emit()
	await _frames(2)
	check(not _app.dialog_open(), "a second press does nothing while it goes")
	await _until(func() -> bool: return not _page._deleting)
	await _page.quiet()
	check(not FileAccess.file_exists(path) and DirAccess.get_files_at(Content.trash_to).size() == 1, "Delete moves it to the recycle bin")
	same("the next one is chosen then", [_page._items.size(), _page._grid.chosen, FileAccess.file_exists(_page._chosen["path"])], [count - 1, at, true])

	var film := _films.path_join(WORLD).path_join("2026-01-02_11-00-00")
	_page._grid.choose(_paths(_page._items).find(film))
	await _page.quiet()
	_write(film.path_join("my notes.txt"), "mine")
	await _yes(del)
	check(FileAccess.file_exists(film.path_join("my notes.txt")) and FileAccess.file_exists(film.path_join("recording.avi")), "a recording's folder with something else in it stays")
	DirAccess.remove_absolute(film.path_join("my notes.txt"))
	DirAccess.make_dir_absolute(film.path_join("kept"))
	await _yes(del)
	check(FileAccess.file_exists(film.path_join("recording.avi")), "or with a folder in it")
	DirAccess.remove_absolute(film.path_join("kept"))
	_app.game._other = 1
	await _yes(del)
	check(FileAccess.file_exists(film.path_join("recording.avi")), "or while Zenith runs")
	_app.game._other = 0
	await _yes(del)
	check(not DirAccess.dir_exists_absolute(film) and DirAccess.dir_exists_absolute(film.get_base_dir()) and FileAccess.file_exists(_films.path_join(WORLD).path_join("2026-01-02_10-00-00/recording.avi")),
		"else the whole folder goes, and no other")


func _yes(del: Button) -> void:
	del.pressed.emit()
	await _frames(3)
	await _press_delete()


func _press_delete(wait := true) -> void:
	for b: Button in _app._dialogs.find_children("*", "Button", true, false):
		if b.text == "Delete":
			b.pressed.emit()
	if wait:
		await _frames(4)
		await _until(func() -> bool: return not _page._deleting)
		await _page.quiet()


func _many() -> void:
	var one := _img(120).save_png_to_buffer()
	for i in 1500:
		_write(_shots.path_join("zenith-%d.png" % (i + 100)), one)
	var from := Time.get_ticks_usec()
	_page._reload()
	var longest := 0
	while _page._listing:
		var at := Time.get_ticks_usec()
		await process_frame
		longest = maxi(longest, Time.get_ticks_usec() - at)
	print("      1500 more listed in %.0f ms, the longest frame %.1f ms" % [(Time.get_ticks_usec() - from) / 1000.0, longest / 1000.0])
	var grid: Control = _page._grid
	check(_page._items.size() > 1500 and grid._cards.size() < 20, "of thousands only the cards in sight are there", grid._cards.size())
	var made := 0
	for i in 60:
		grid.scroll_vertical = i * 900
		await _frames(2)
		made = maxi(made, _page._looking.size())
		if grid._cards.size() >= 24:
			check(false, "while it scrolls too", grid._cards.size())
	await _page.quiet()
	check(made <= 2, "few pictures are made at once", made)
	for i in 80:
		grid.choose(i * 12)
		await _page.quiet()
	check(_page._looks.size() <= 150, "and not all are kept", _page._looks.size())
	var folder := Paths.cache_dir().path_join("captures")
	for i in 650:
		_write(folder.path_join("%d.jpg" % i), "x")
	_page._looks.clear()
	_shot("zenith-9999.png", 33)
	_page._reload()
	await _page.quiet()
	check(DirAccess.get_files_at(folder).size() <= 601, "nor in the cache folder", DirAccess.get_files_at(folder).size())
