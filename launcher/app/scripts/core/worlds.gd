extends RefCounted
## Which world each save is of, so that hundreds of saves are a list of a few dozen worlds. All saves of one world have the
## same level-init.dat, and its checksum stands in the list at the end of the save's zip. That list and the preview picture
## are all that is ever read of a save: nothing of Factorio's own is opened. Zenith knows a world by the same number
## (client save_files.gd world_mark).
##
## A save that is being written has no list yet. It is left out until it has, or until nobody has written to it for a while.
##
## Reading goes on a worker, a few saves at a time. What was read is kept in the cache folder, by path, time and size, so the
## next time only what changed is read. Until a save was read it is a world of its own, and so is one that can't be.

const Installs := preload("res://scripts/core/installs.gd")
const Paths := preload("res://scripts/core/paths.gd")
const Picture := preload("res://scripts/core/picture.gd")
const Saves := preload("res://scripts/core/saves.gd")

const WRITING := 10  # seconds after its last change in which a zip without its end is one that is being written
const LIKE := 1  # another number when something else is kept
const MOST_KEPT := 8 * 1024 * 1024  # bytes of the file it is kept in
const TURN := 200  # ms of reading before the window hears of it; closing waits no longer than that and one save
const MOST_FILES := 10000  # in one save
const MOST_LIST := 4 * 1024 * 1024  # bytes of its zip's list
const END := 22  # bytes of what stands at a zip's end, before its comment

const SMALL := Vector2i(160, 160)
const PICTURES := 120  # small ones in memory
const ASKED := 60  # pictures waited for: more cards than that aren't in sight

signal read  # all that was asked for is known
signal pictured(path: String)  # small(path) has an answer

static var INIT := "level-init.dat".to_ascii_buffer()
static var PREVIEW := "preview.jpg".to_ascii_buffer()

var app: Object
var _known := {}  # path -> [modified, size, mark ("" without one), has a picture, is whole]
var _read_at := {}  # path -> when, of those that weren't whole
var _todo := {}  # path -> [modified, size]
var _all := {}  # the paths there are; what is known of others is let go
var _reading := false
var _pictures := {}  # path -> [modified, Texture2D or null], the longest there first
var _asked: Array[String] = []
var _loading := false


func setup(a: Object) -> void:
	app = a
	_known = _kept()


## Whether all of these saves were read as they are now.
func knows(saves: Array) -> bool:
	return saves.all(_knows)


func _knows(save: Dictionary) -> bool:
	return _is_known(str(save["path"]), [int(save["modified"]), int(save["size"])])


## One that was being written when it was read may have its end by now, with the same size and time.
func _is_known(path: String, stamp: Array) -> bool:
	if not _known.has(path) or _known[path][0] != stamp[0] or _known[path][1] != stamp[1]:
		return false
	var at := int(_read_at.get(path, 0))
	return _known[path][4] or absi(at - int(stamp[0])) >= WRITING or int(Time.get_unix_time_from_system()) - at < 2


## Reads those of `saves` that aren't known; `read` says when. `all`: saves.list().
func look(saves: Array, all: Array) -> void:
	_all = {}
	for s: Dictionary in all:
		_all[str(s["path"])] = true
	for s: Dictionary in saves:
		if not _knows(s):
			_todo[str(s["path"])] = [int(s["modified"]), int(s["size"])]
	if _reading or _todo.is_empty():
		return
	_reading = true
	while not _todo.is_empty():
		var some := {}
		for path: String in _todo:
			if not _is_known(path, _todo[path]):
				some[path] = _todo[path]
		_todo = {}
		while not some.is_empty():
			var got: Dictionary = await Installs.on_worker(_read_some.bind(some.duplicate()))
			_known.merge(got, true)
			for path: String in got:
				some.erase(path)
				_read_at.erase(path)
				if not got[path][4]:
					_read_at[path] = int(Time.get_unix_time_from_system())
			if not some.is_empty():
				continue
			for path: String in _known.keys():
				if not _all.has(path):
					_known.erase(path)
			await Installs.on_worker(_keep.bind(_known.duplicate()))
	_reading = false
	read.emit()


## A save gets another name in a moment: it needn't be read again. Without that file, or with another one there, this says nothing.
func renamed(path: String, to: String) -> void:
	if _known.has(path):
		_known[to] = _known[path]


static func _read_some(todo: Dictionary) -> Dictionary:
	var out := {}
	var until := Time.get_ticks_msec() + TURN
	for path: String in todo:
		out[path] = todo[path] + look_into(path)
		if Time.get_ticks_msec() > until:
			break
	return out


# --- what a save is of -------------------------------------------------------------------------------------------------

## [the mark of its world, "" without one; whether it has a picture; whether it is a whole zip], by the list at its end. Every number in it is somebody's claim.
static func look_into(path: String) -> Array:
	var nothing := ["", false, false]
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() < END:
		return nothing
	var length := f.get_length()
	var end := PackedByteArray()
	var at := -1
	for tail: int in [mini(length, 1024), mini(length, END + 65535)]:  # there is hardly ever a comment
		f.seek(length - tail)
		end = f.get_buffer(tail)
		at = _end_in(end)
		if at >= 0:
			break
	if at < 0:
		return nothing
	var count := end.decode_u16(at + 10)
	var size := end.decode_u32(at + 12)
	var start := end.decode_u32(at + 16)
	if count > MOST_FILES or size > MOST_LIST or start + size > length - end.size() + at:
		return nothing
	f.seek(start)
	var list := f.get_buffer(size)
	var mark := ""
	var marked := false
	var picture := false
	var p := 0
	for i in count:
		if p + 46 > list.size() or list.decode_u32(p) != 0x02014b50:
			return nothing
		var past := p + 46 + list.decode_u16(p + 28)
		if past > list.size():
			return nothing
		var name := list.slice(maxi(p + 46, list.rfind(0x2F, past - 1) + 1), past)
		if name == INIT and not marked:  # the first one counts, as in Zenith
			marked = true
			mark = "%08x" % list.decode_u32(p + 16) if list.decode_u32(p + 24) > 0 else ""  # nothing at all is the same in every world
		elif name == PREVIEW:
			picture = true
		p = past + list.decode_u16(p + 30) + list.decode_u16(p + 32)
	return [mark, picture, true]


static func _end_in(end: PackedByteArray) -> int:
	var at := end.size() - END
	while at >= 0:
		if end.decode_u32(at) == 0x06054b50 and at + END + end.decode_u16(at + 20) == end.size():
			return at
		at = end.rfind(0x50, at - 1) if at > 0 else -1
	return -1


# --- the worlds --------------------------------------------------------------------------------------------------------

## The saves of saves.list() with what is known of each: `world` (the same for all saves of one), `mark` ("" when it isn't
## known), `inside` (its name among those of its world), `writing` (left out: it isn't whole yet), `title` (its name where it stands alone: an autosave says
## which world it is of) and `picture` (the save whose picture is shown for it: its own, else the newest there is of its world,
## "" without any). `joined`: saves of both folders are one world's.
func told(all: Array, joined := true) -> Array:
	var out: Array = []
	var names := {}  # world, and world + source -> the newest name that a player gave
	var pictures := {}
	for s: Dictionary in all:
		var t := s.duplicate()
		var path := str(s["path"])
		var known: Array = _known[path] if _knows(s) else []
		t["writing"] = not known.is_empty() and not known[4] and absi(int(Time.get_unix_time_from_system()) - int(s["modified"])) < WRITING
		t["mark"] = known[2] if not known.is_empty() else ""
		t["world"] = t["mark"] if t["mark"] != "" else "path|" + path
		t["picture"] = path if known.is_empty() or known[3] else ""
		if _given(str(s["name"])):
			for key: String in [t["world"], t["world"] + str(s["source"])]:
				if not names.has(key):
					names[key] = str(s["name"])
		if t["picture"] != "" and not pictures.has(t["world"]):
			pictures[t["world"]] = path
		out.append(t)
	for t: Dictionary in out:
		if t["picture"] == "":
			t["picture"] = pictures.get(t["world"], "")
		t["inside"] = str(t["name"])
		if Saves.is_autosave_name(str(t["name"])):
			t["inside"] = Saves.autosave_title(str(t["name"]))
			var of := str(names.get(t["world"] + ("" if joined else str(t["source"])), names.get(t["world"], "")))
			if of != "":
				t["title"] = "%s of %s" % [t["inside"], of]
	return out


## Whether a player gave a save this name, and not Factorio or Zenith.
static func _given(name: String) -> bool:
	return not Saves.is_autosave_name(name)


## told()'s saves by their worlds: [{id, world, title, saves}], each world and its saves in the order they came in. Not `joined`,
## a world with saves in both folders is one in each.
static func group(saves: Array, joined := true) -> Array:
	var by_id := {}
	for s: Dictionary in saves:
		var id := str(s["world"]) if joined else "%s|%s" % [s["source"], s["world"]]
		if not by_id.has(id):
			by_id[id] = {"id": id, "world": s["world"], "title": "", "saves": []}
		var w: Dictionary = by_id[id]
		(w["saves"] as Array).append(s)
		if w["title"] == "" and _given(str(s["name"])):
			w["title"] = str(s["title"])
	for w: Dictionary in by_id.values():
		if w["title"] == "":
			w["title"] = str(w["saves"][0]["title"])
	return by_id.values()


## Whether these saves lie in different folders.
static func scattered(saves: Array) -> bool:
	return saves.any(func(s: Dictionary) -> bool: return place(s) != place(saves[0]))


## The same for a row, which has little room: a folder in Factorio's by its own name, a long one shortened.
static func short_place(save: Dictionary) -> String:
	var under := str(save["under"]).get_file()
	return place(save) if under == "" else "in \"%s\"" % (under if under.length() <= 12 else under.left(11).strip_edges() + "…")


## "in Zenith's folder", "in Factorio's folder, Old bases"
static func place(save: Dictionary) -> String:
	if str(save["source"]) == "custom":  # `under` begins with the folder that was added
		return "in " + str(save["under"])
	if save.get("moved", false):  # `under` begins with the folder
		return "in Factorio's saves, " + str(save["under"])
	return "in %s folder%s" % ["Zenith's" if str(save["source"]) == "zenith" else "Factorio's", ", " + str(save["under"]) if str(save["under"]) != "" else ""]


## Makes a second save of a world of Zenith's that lies in Factorio's folder: among Zenith's own, because the launcher writes
## nothing in there. "" or why not. For those in Zenith's folder there is saves.duplicate().
func duplicate(save: Dictionary) -> String:
	var saves: Object = app.get("saves")
	var path := str(save["path"])
	if bool((app.get("game") as Object).call("running")):
		return "Close Zenith first: this may be the world that is open."
	var no := str(saves.call("_not_now", path))
	var old := str(saves.call("zenith_dir"))
	var into := Saves.Moved.home(app, old)
	if no == "" and Saves.Moved.unfinished(app, into.path_join("a.zip")):
		no = Saves.Moved.HALF
	if no == "" and into == old:
		no = str(saves.call("folder_problem"))
	if no != "":
		return no
	var to := str(await saves.call("_work", Saves._copy_new.bind(path, into, Saves.usable(path.get_file().get_basename() + " copy"))))
	if to == "":
		return "The copy couldn't be written. Check that the disk has room."
	saves.call("_note_copy", to)
	saves.emit_signal("changed")
	return ""


# --- small pictures ----------------------------------------------------------------------------------------------------

## The picture in a save that told() names, small enough for a list; null until `pictured`, and when there is none.
func small(path: String) -> Texture2D:
	if not _known.has(path) or not _known[path][3]:
		return null
	if _pictures.has(path) and _pictures[path][0] == _known[path][0]:
		return _pictures[path][1]
	_asked.erase(path)
	_asked.append(path)
	if _asked.size() > ASKED:
		_asked.pop_front()
	_load_pictures()
	return null


func _load_pictures() -> void:
	if _loading:
		return
	_loading = true
	while not _asked.is_empty():
		var path: String = _asked.pop_back()  # the one asked for last is the one being looked at
		if not _known.has(path):
			continue
		var known: Array = _known[path]
		var image: Variant = await Installs.on_worker(_small_of.bind(path, _picture_file(path, known)))
		_pictures.erase(path)
		if _pictures.size() >= PICTURES:
			_pictures.erase(_pictures.keys()[0])
		_pictures[path] = [known[0], ImageTexture.create_from_image(image as Image) if image is Image else null]
		pictured.emit(path)
	_loading = false


static func _small_of(path: String, file: String) -> Image:
	var kept := Picture.of_file(file, SMALL) if FileAccess.file_exists(file) else null
	if kept != null:
		kept.generate_mipmaps()
		return kept
	var image := Saves.read_preview(path)
	if image == null:
		return null
	var s := minf(1.0, float(SMALL.x) / maxi(image.get_width(), image.get_height()))
	image.resize(maxi(1, int(image.get_width() * s)), maxi(1, int(image.get_height() * s)), Image.INTERPOLATE_LANCZOS)
	DirAccess.make_dir_recursive_absolute(file.get_base_dir())
	if image.save_jpg(file + ".part", 0.85) == OK:
		DirAccess.rename_absolute(file + ".part", file)
	image.generate_mipmaps()
	return image


# --- the cache ---------------------------------------------------------------------------------------------------------

static func _folder() -> String:
	return Paths.cache_dir().path_join("worlds")


static func _picture_file(path: String, known: Array) -> String:
	return _folder().path_join(("%s|%d|%d" % [path, known[0], known[1]]).sha256_text().left(32) + ".jpg")


static func _kept() -> Dictionary:
	var out := {}
	var file := _folder().path_join("worlds.json")
	var f := FileAccess.open(file, FileAccess.READ) if FileAccess.file_exists(file) else null
	if f == null or f.get_length() > MOST_KEPT:
		return out
	var json := JSON.new()
	if json.parse(f.get_buffer(f.get_length()).get_string_from_utf8()) != OK or not json.data is Dictionary:
		return out
	var data: Dictionary = json.data
	if not data.get("like") is float or int(data["like"]) != LIKE or not data.get("saves") is Dictionary:
		return out
	for path: String in data["saves"]:
		var k: Variant = data["saves"][path]
		if k is Array and k.size() == 5 and k[0] is float and k[1] is float and k[2] is String and k[3] is bool and k[4] is bool:
			out[path] = [int(k[0]), int(k[1]), k[2], k[3], k[4]]
	return out


## Writes down what is known, and removes the pictures of saves that are gone or changed.
static func _keep(known: Dictionary) -> void:
	var whole := {}  # the others may have their end by the next time, with the same size and second
	for path: String in known:
		if known[path][4]:
			whole[path] = known[path]
	Paths.write_file(_folder().path_join("worlds.json"), JSON.stringify({"like": LIKE, "saves": whole}).to_utf8_buffer())
	var used := {}
	for path: String in known:
		used[_picture_file(path, known[path]).get_file()] = true
	for old in DirAccess.get_files_at(_folder()):
		if old.ends_with(".jpg") and not used.has(old):
			DirAccess.remove_absolute(_folder().path_join(old))
