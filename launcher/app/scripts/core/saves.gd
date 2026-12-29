extends RefCounted
## The worlds: Zenith's saves (its [factorio] saves setting, else saves/ in its user folder), Factorio's own, and those in folders
## the player added ("custom"), which are only read too and always played as a copy.
## Factorio's folder is only read. A Zenith that can plays a save there as it is (in_place.gd) and writes it back itself; for
## any other bring_in() copies it out before it is played. backup, restore, duplicate and bring_in copy on another thread, so
## they are awaited.
##
## A save is {path, name, title, modified, size, source, under, played, started, in_place}; `title` is what to show: for an autosave
## also the world it is of, `under` the folder it is in below the saves' own. `started`: when Zenith was last started with it
## from here, 0 for never. `played` is when it was last played as far as the launcher knows: a copy it made has its original's time, or that of
## the copying, and hasn't been played until Zenith has saved it or was started with it. `in_place`: one of Factorio's that
## Zenith plays as it is; when Factorio saved it says nothing about Zenith, so only a start and Zenith's own note count.
## `moved`: Zenith's own in every way, `source` too, but in Zenith's folder among Factorio's (moved.gd).

const Installs := preload("res://scripts/core/installs.gd")
const Paths := preload("res://scripts/core/paths.gd")
const Content := preload("res://scripts/core/content.gd")
const InPlace := preload("res://scripts/core/in_place.gd")
const Moved := preload("res://scripts/core/moved.gd")

const BIN := "res://scripts/core/bin.gd"  # not there at the start
const DEEPEST := 3  # folders of saves inside folders
const MOST_FOLDERS := 12  # that a player adds
const MOST_LOOKED := 500  # folders looked through in one of those: it can be any folder
const MOST_FOUND := 3000  # and zips
const PREVIEWS_KEPT := 120
const PREVIEW_SIZE := 512
const LONGEST := 200  # bytes of a name: Linux allows 255 with ".zip" and a backup's date, and a letter can take four
const TRIES := 20  # names for a copy, when each is taken while it is made
const SOON := 120  # seconds a backup may seem to be from later than now: several in one second
const ZENITHS_BACKUPS := "zenith-backups.json"  # beside them: those Zenith made (client save_files.gd backup)
const MAX_PREVIEW := 16 * 1024 * 1024  # bytes of the picture in a save

signal changed
## preview(path) has an answer now.
signal preview_ready(path: String)

var app: Object
## Why bring_in() or restore() last answered "".
var error := ""
var _previews := {}  # "path|modified" -> Texture2D or null
var _wanted: Array[String] = []
var _loading := false
var _copying := 0
var _ending := false
var no_bin := false  # the last backup that was to go had no recycle bin to go to


func setup(a: Object) -> void:
	app = a
	(func() -> void:  # when all parts are there
		var game: Object = app.get("game")
		if game != null and game.has_signal("ended"):
			game.connect("ended", func(_code: int) -> void: thin_backups())).call_deferred()


## The folder of the saves Zenith plays, and the only one the launcher changes. A setting that points into Factorio's
## own folder isn't followed: those saves are Factorio's.
func zenith_dir() -> String:
	var said := setting_dir()
	return Paths.zenith_user_dir().path_join("saves") if is_factorios(said) else said


## The folder Zenith itself takes for its saves, whatever that is.
func setting_dir() -> String:
	var said: Variant = (app.get("zenith") as Object).call("get_value", "factorio", "saves", "")
	return zenith_path(str(said), "saves")


## A folder as Zenith reads it: from its own program's folder when it isn't a whole path, `usual` in its user folder
## when it is empty.
func zenith_path(said: String, usual: String) -> String:
	said = said.strip_edges().replace("\\", "/")
	if said != "" and said.is_relative_path():
		var installs: Object = app.get("installs")
		var now: Dictionary = installs.call("current") if installs != null else {}
		said = str(now["dir"]).path_join(said) if not now.is_empty() else ""
	return said.simplify_path() if said != "" else Paths.zenith_user_dir().path_join(usual)


## True for anything in a folder Factorio keeps its own files in, by whatever name: its saves folder, or one in it, can be a
## link to a folder that Zenith's setting names too.
func is_factorios(path: String) -> bool:
	var factorio: Object = app.get("factorio")
	var real := Installs.real_path(path)
	for dir: String in factorio.call("write_dirs") if factorio != null else []:
		if Installs.is_under(path, dir):
			return true
		var theirs := dir.path_join("saves")
		if not DirAccess.dir_exists_absolute(theirs):
			continue
		var places: Array = [dir, theirs]
		for sub in DirAccess.get_directories_at(theirs):
			places.append(theirs.path_join(sub))
		for place: String in places:
			var its := Installs.real_path(place)
			if (real == "" and its == "") or Installs.is_under(real, its):  # (both unknown: they may be the same)
				return true
	return false


## Why nothing can be copied to Zenith's worlds, or "": also its usual folder can be a link into Factorio's.
func folder_problem() -> String:
	return "Zenith's worlds folder, %s, leads into Factorio's own folder, so nothing is put there. Choose another one in Settings, Factorio and saves." % zenith_dir() if is_factorios(zenith_dir()) else ""


## Whether a save is one of Zenith's, which the launcher may rename, copy and delete.
func is_own(path: String) -> bool:
	return is_zenith(path) or Moved.has(app, path)


## True for a save in Zenith's own folder: the launcher may change it, and any Zenith plays it as it is.
func is_zenith(path: String) -> bool:
	return Installs.is_under(path, zenith_dir()) and not is_factorios(path)


## The folders the player added, as they were chosen: one can be on a drive that isn't there now.
func folders() -> Array[String]:
	var out: Array[String] = []
	var kept: Variant = (app.get("config") as Object).call("get_value", "worlds", "folders")
	for dir: Variant in kept if kept is Array else []:
		if dir is String and dir != "":
			out.append(dir)
	return out


## "" or why it can't be added.
func add_folder(path: String) -> String:
	path = path.strip_edges().replace("\\", "/").simplify_path()
	if path == "" or not DirAccess.dir_exists_absolute(path):
		return "That folder isn't there."
	if path.trim_suffix("/").get_file() == "" or path.trim_suffix("/").ends_with(":"):
		return "That is a whole drive. Choose the folder the saves are in."
	var now := folders()
	if is_factorios(path) or Installs.is_under(path, zenith_dir()) or now.any(func(dir: String) -> bool: return Installs.is_under(path, dir)):
		return "The saves in that folder are in the list already."
	if now.size() >= MOST_FOLDERS:
		return "There is room for %d folders. Take one off the list first." % MOST_FOLDERS
	now.append(path)
	(app.get("config") as Object).call("set_value", "worlds", "folders", Array(now))
	changed.emit()
	return ""


## Off the list; nothing in it is touched.
func forget_folder(path: String) -> void:
	(app.get("config") as Object).call("set_value", "worlds", "folders", Array(folders()).filter(func(dir: String) -> bool: return dir != path))
	changed.emit()


## Newest first.
func list() -> Array:
	Moved.mend()
	_end_rename()
	var out: Array = []
	var factorio: Object = app.get("factorio")
	var places: Array = []
	for dir: String in factorio.call("write_dirs") if factorio != null else []:
		places.append([dir.path_join("saves"), "factorio"])
	places.append([zenith_dir(), "zenith"])
	for dir in folders():  # last: what is Zenith's or Factorio's too stays theirs
		places.append([dir, "custom"])
	var there := {}
	for place: Array in places:  # one folder can have two names, and a save in it is one save: Factorio's, when it is in its folder
		var found: Array = []
		var custom := str(place[1]) == "custom"
		_scan(place[0], place[1], found, 0, str(place[0]).get_file() if custom else "", [MOST_LOOKED] if custom else [])
		var real := Installs.real_path(place[0]) if not found.is_empty() else ""
		var its := {}  # (within one folder each is its own, also where two names are one for _key())
		for s: Dictionary in found:
			var key := _key((real if real != "" else str(place[0])).path_join(str(s["path"]).substr(str(place[0]).length())))
			if not there.has(key):
				its[key] = true
				out.append(s)
		there.merge(its)
	var combined := Moved.dir() if Moved.on(app) else ""
	if combined != "":
		var second := Moved.second_ones()
		out = out.filter(func(s: Dictionary) -> bool: return not second.has(s["path"]))
	for s: Dictionary in out:
		s["moved"] = combined != "" and str(s["source"]) == "factorio" and Installs.is_under(str(s["path"]), combined)
		if s["moved"]:
			s["source"] = "zenith"
	var installs: Object = app.get("installs")
	var now: Dictionary = installs.call("current") if installs != null else {}
	var able := InPlace.applies(app, now)
	if able:
		out = out.filter(func(s: Dictionary) -> bool: return (str(s["source"]) == "zenith" and not s["moved"]) or not InPlace.half_written(str(s["path"])))
	var origins := _origins() if out.any(func(s: Dictionary) -> bool: return is_autosave_name(str(s["name"]))) else {}
	for s: Dictionary in out:
		s["title"] = _title(s, origins)
	var copies := _noted("copies")
	var started := _noted("played")
	var last := InPlace.last_in_zenith() if able else {}
	var theirs := InPlace.factorios_dir() if able else ""  # what InPlace.plays() asks for each save, asked once
	for s: Dictionary in out:
		var key := _key(str(s["path"]))
		var saved := 0 if int(copies.get(key, -1)) == int(s["modified"]) else int(s["modified"])
		s["in_place"] = theirs != "" and (str(s["source"]) == "factorio" or s["moved"]) and Installs.is_under(str(s["path"]), theirs)
		s["in_place"] = s["in_place"] or (s["moved"] and not able and Moved.plays(app, str(s["path"]), now))
		if s["in_place"] and not s["moved"]:
			saved = 0
		if not last.is_empty() and (s["in_place"] or s["source"] == "zenith") and _key(str(last["path"])) == key:
			saved = maxi(saved, int(last["at"]))
		s["started"] = int(started.get(key, 0))
		s["played"] = maxi(saved, int(s["started"]))
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["modified"]) != int(b["modified"]):
			return int(a["modified"]) > int(b["modified"])
		return int(a["played"]) > int(b["played"]) if a["played"] != b["played"] else str(a["path"]) < str(b["path"]))
	return out


## The save played last in Zenith, or {}. Of copies nobody has played yet, the newest; one of Factorio's only when Zenith plays
## it as it is and has done so.
## `all`: list(), when it was read already.
func latest(all: Array = list()) -> Dictionary:
	var best := {}
	for s: Dictionary in all:
		if is_world(s) and (best.is_empty() or int(s["played"]) > int(best["played"])):
			best = s
	return best


## Whether a save of list() is one to go on with: Zenith's own, or one of Factorio's that was played as it is.
static func is_world(save: Dictionary) -> bool:
	return str(save["source"]) == "zenith" or (bool(save.get("in_place", false)) and int(save["played"]) > 0)


## Zenith was started with this save (game.gd). Its file only changes when the player saves.
func was_played(path: String) -> void:
	_note("played", path, int(Time.get_unix_time_from_system()))


# The launcher's own notes about saves, in its settings: "copies" {save: the time its file had when it was made} and
# "played" {save: when Zenith was started with it}.

static func _key(path: String) -> String:
	return Paths.place(path)


## A note means the save that was at its path when it was written (Moved.now_at), and stands here under where that one is now. "since", a fourth
## one: {save: when it came to its place}, for a place that Zenith had moved another one away from.
func _noted(what: String) -> Dictionary:
	var kept: Variant = (app.get("config") as Object).call("get_value", "worlds", what)
	if not kept is Dictionary or (kept as Dictionary).is_empty():
		return {}
	var moves := Moved.moves()
	if moves.is_empty():
		return kept
	var since: Variant = (app.get("config") as Object).call("get_value", "worlds", "since")
	var stood := func(key: String, at: int) -> String: return _key(Moved.now_at(key, at, moves, int(since.get(key, 0)) if since is Dictionary else 0))
	var out := {}
	for key: String in kept:
		var value: Variant = kept[key]
		if what == "backups":
			if value is Dictionary and value.get("of") is String:
				value = (value as Dictionary).duplicate()
				value["of"] = stood.call(str(value["of"]), int(value.get("at", 0)))
			out[key] = value
		else:
			var now: String = stood.call(key, int(value))
			out[now] = maxi(int(value), int(out.get(now, 0)))
	return out


## `value` 0 forgets it; so are saves that are gone, unless Zenith's list can't be read: they may only have been moved.
func _note(what: String, path: String, value: int) -> void:
	var before := _noted(what)
	var sure := Moved.read_moves() != null
	var now := {}
	for key: String in before:
		if key != _key(path) and (not sure or FileAccess.file_exists(key)):
			now[key] = before[key]
	if value > 0:
		now[_key(path)] = value
	if now != before:
		(app.get("config") as Object).call("set_value", "worlds", what, now)


## A save has come to `path`: a copy, or one with a new name. What was noted there before is of the one that Zenith moved away from there, and is
## written down as that; what is noted from now on is of this one, also when it is from an earlier time.
func _came(path: String) -> void:
	var key := _key(path)
	var from := {}
	for m: Dictionary in Moved.moves():
		from[_key(str(m["from"]))] = true
	if not from.has(key):
		return
	var config: Object = app.get("config")
	for what: String in ["copies", "played", "backups"]:
		var all := _noted(what)
		if not all.is_empty():
			config.call("set_value", "worlds", what, all)
	var since: Variant = config.call("get_value", "worlds", "since")
	var now := {}
	for old: String in since if since is Dictionary else {}:
		if from.has(old):
			now[old] = since[old]
	now[key] = int(Time.get_unix_time_from_system())
	config.call("set_value", "worlds", "since", now)


func _note_copy(path: String) -> void:
	_came(path)
	_note("copies", path, FileAccess.get_modified_time(path))
	_note("played", path, 0)


## `left`: [how many folders may still be looked through], [] for no limit.
static func _scan(path: String, source: String, out: Array, depth: int, under := "", left := []) -> void:
	if not left.is_empty():
		left[0] -= 1
		if left[0] < 0 or out.size() >= MOST_FOUND:
			return
	var dir := DirAccess.open(path) if DirAccess.dir_exists_absolute(path) else null
	if dir == null:
		return
	for file in dir.get_files():
		if file.to_lower().ends_with(".zip"):
			var full := path.path_join(file)
			out.append({"path": full, "name": file.get_basename(), "title": file.get_basename(), "source": source, "under": under,
				"modified": FileAccess.get_modified_time(full), "size": FileAccess.get_size(full)})
	if depth >= DEEPEST:
		return
	for sub in dir.get_directories():
		if source == "zenith" and sub == Moved.KEPT:
			continue
		if not sub.begins_with(".") and not dir.is_link(path.path_join(sub)):
			var whole := depth == 0 and source == "factorio" and sub == Moved.FOLDER  # (what was in Zenith's folder is one deeper now)
			_scan(path.path_join(sub), source, out, depth if whole else depth + 1, under.path_join(sub), left)


## Which world each autosave is of, as Zenith notes it (client saves.gd ORIGINS_FILE): the path in small letters -> entry.
func _origins() -> Dictionary:
	var file := InPlace.data_dir(app).path_join("autosave-origins.json")
	if not FileAccess.file_exists(file):
		return {}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(file)) != OK or not json.data is Dictionary:
		return {}
	var by_path: Variant = (json.data as Dictionary).get("by_path", {})
	return by_path if by_path is Dictionary else {}


static func _title(save: Dictionary, origins: Dictionary) -> String:
	var name := str(save["name"])
	if not is_autosave_name(name):
		return name
	var entry: Variant = origins.get(str(save["path"]).simplify_path().to_lower())
	if entry is Dictionary and int((entry as Dictionary).get("size", 0)) in [0, int(save["size"])]:
		var origin := str((entry as Dictionary).get("moved_name", (entry as Dictionary).get("origin", "")))  # (moved among Factorio's)
		if origin != "":
			return "%s of %s" % [autosave_title(name), origin]
	return autosave_title(name)


## "Autosave 3" for "_autosave3".
static func autosave_title(name: String) -> String:
	return "Autosave " + name.trim_prefix("_autosave").trim_prefix("-") if name != "_autosave" else "Autosave"


# --- previews ------------------------------------------------------------------------------------------------------

## The picture inside the save (Factorio's preview.jpg; saves made by Zenith's server have none), or null. The first
## time it is null and the zip is read on another thread; preview_ready says when to ask again.
func preview(path: String) -> Texture2D:
	var key := _preview_key(path)
	if _previews.has(key):
		return _previews[key]
	if not _wanted.has(path):
		_wanted.append(path)
		_load_previews()
	return null


static func _preview_key(path: String) -> String:
	return "%s|%d" % [path, FileAccess.get_modified_time(path)]


func _load_previews() -> void:
	if _loading:
		return
	_loading = true
	while not _wanted.is_empty():
		var path: String = _wanted.pop_back()  # the one asked for last is the one being looked at
		var key := _preview_key(path)
		var image: Variant = await Installs.on_worker(read_preview.bind(path))
		if _previews.size() >= PREVIEWS_KEPT:
			_previews.clear()
		_previews[key] = ImageTexture.create_from_image(image as Image) if image is Image else null
		preview_ready.emit(path)
	_loading = false


static func read_preview(path: String) -> Image:
	var zip := ZIPReader.new()
	if zip.open(path) != OK:
		return null
	var image: Image = null
	for file in zip.get_files():
		if file.get_file() == "preview.jpg" and file.count("/") <= 1:
			if Content.small(path, file, MAX_PREVIEW):
				var picture: GDScript = load("res://scripts/core/picture.gd")
				image = picture.call("from", zip.read_file(file))  # not one that says it is huge
			break
	zip.close()
	if image != null and maxi(image.get_width(), image.get_height()) > PREVIEW_SIZE:
		var s := float(PREVIEW_SIZE) / maxi(image.get_width(), image.get_height())
		image.resize(maxi(1, int(image.get_width() * s)), maxi(1, int(image.get_height() * s)), Image.INTERPOLATE_LANCZOS)
	return image


# --- changing them -------------------------------------------------------------------------------------------------

## The path to play for any save where Zenith would write into it: a Zenith save's own, else that of a copy in Zenith's
## folder, never Factorio's file.
## A copy made before that is still the same is used again. "" when it couldn't be copied (`error` says why).
func bring_in(path: String) -> String:
	error = _not_now(path)
	if error != "":
		return ""
	if is_zenith(path):
		if FileAccess.file_exists(path):
			return path
		error = InPlace.gone_words(path)
		return ""
	error = InPlace.gone_words(path) if not FileAccess.file_exists(path) else folder_problem()
	if error != "":
		return ""
	var name := path.get_file().get_basename()
	var same := zenith_dir().path_join(path.get_file() if usable(name) == name else usable(name) + ".zip")
	if bool(await _work(_is_same.bind(path, same))):
		return same
	var to := str(await _work(_copy_new.bind(path, zenith_dir(), usable(name))))
	if to == "":
		error = "The save couldn't be copied into Zenith's folder. Check that it is still there and that the disk has room."
		return ""
	_note_copy(to)
	changed.emit()
	return to


static func _is_same(path: String, other: String) -> bool:
	return FileAccess.file_exists(other) and FileAccess.get_size(other) == FileAccess.get_size(path) \
		and FileAccess.get_md5(other) == FileAccess.get_md5(path)


## Installs.on_worker(), counted for under_way().
func _work(work: Callable) -> Variant:
	_copying += 1
	var answer: Variant = await Installs.on_worker(work)
	_copying -= 1
	return answer


## What closing the launcher now would cut short, as a sentence for the player; "" when nothing is being copied.
func under_way() -> String:
	return "A world is still being copied. The copy may be missing if you close now; the world itself stays as it is." if _copying > 0 else ""


## Copies beside the target first, so a copy cut short is never taken for a save. False too when something has the name by the end.
static func _copy(from: String, to: String) -> bool:
	return _copied(from, to, func() -> String: return to)


## Copies a save into `dir` under a name that nothing has, the first of free_path(): the new path, or "". A world that Zenith or Factorio
## put there while this was copying keeps its name, and the copy gets the next one.
static func _copy_new(from: String, dir: String, name: String) -> String:
	var made := [""]
	var next := func() -> String:
		made[0] = free_path(dir, name)
		return made[0]
	return made[0] if _copied(from, next.call(), next) else ""


static func _copied(from: String, to: String, name: Callable) -> bool:
	if not FileAccess.file_exists(from):
		return false
	DirAccess.make_dir_recursive_absolute(to.get_base_dir())
	var part := to + ".part"
	if not Paths.copy_file(from, part):
		return false
	for i in TRIES:
		var path := str(name.call())
		if Paths.give_name(part, path):
			return true
		if not Paths.is_there(path):
			break
	DirAccess.remove_absolute(part)
	return false


## "name", "name (2)", ...: the first that isn't taken in `dir`.
static func free_path(dir: String, name: String) -> String:
	var path := dir.path_join(name + ".zip")
	var n := 2
	while InPlace.taken(dir, path.get_file().get_basename()):
		path = dir.path_join("%s (%d).zip" % [name, n])
		n += 1
	return path


static func backups_dir() -> String:
	return Paths.zenith_user_dir().path_join("save-backups")


## `path`'s backups, or with "" all there are, newest first: [{path, name: the save's, title: that in words, made (unix), size}]. When one was
## made is in its name: the file has the time of the world it is of.
func backups(path := "") -> Array:
	var out: Array = []
	var whose := _backed_up(path) if path != "" else {}
	var bias := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var name_of := RegEx.create_from_string("^(.+) (\\d{4}-\\d\\d-\\d\\d) (\\d\\d)-(\\d\\d)( \\(\\d+\\))?$")
	var there := DirAccess.get_files_at(backups_dir()) if DirAccess.dir_exists_absolute(backups_dir()) else PackedStringArray()
	var bin := load(BIN) as GDScript
	for file in there:
		var of := str(bin.call("of", file))
		if of != "" and _copying == 0 and bool(bin.call("rescue", backups_dir().path_join(of))):  # a launcher was stopped just then
			there.append(of)  # under its name again; where that didn't work it is tried the next time
	for file in there:
		var m := name_of.search(file.get_basename())
		if file.get_extension().to_lower() != "zip" or m == null:
			continue
		var full := backups_dir().path_join(file)
		if path != "" and not (bool(whose.get(file, m.get_string(1).to_lower() == path.get_file().get_basename().to_lower())) and _same_world(path, full)):
			continue
		var made := int(Time.get_unix_time_from_datetime_string("%sT%s:%s:00" % [m.get_string(2), m.get_string(3), m.get_string(4)])) - bias
		out.append({"path": full, "name": m.get_string(1), "title": _title({"name": m.get_string(1), "path": ""}, {}), "made": made, "size": FileAccess.get_size(full), "nth": int(m.get_string(5))})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["made"] != b["made"]:
			return int(a["made"]) > int(b["made"])
		return int(a["nth"]) > int(b["nth"]) if a["nth"] != b["nth"] else str(a["path"]) > str(b["path"]))  # "(2)" came after the one without
	return out


## Whose backups are, as far as Zenith or the launcher noted it, whatever they are called: {the backup: whether it is of `path`}. One of a save that
## is gone isn't in it: then the name says it.
func _backed_up(path: String) -> Dictionary:
	var its := {}
	var own := _noted("backups")
	for file: String in own:
		if own[file] is Dictionary and str(own[file].get("is", "-")) == _stamp(backups_dir().path_join(file)):
			its[file] = str(own[file].get("of", ""))
	var zeniths: Variant = _notes(backups_dir().path_join(ZENITHS_BACKUPS), "made")
	for file: String in zeniths if zeniths is Dictionary else {}:
		if zeniths[file] is Dictionary and str(zeniths[file].get("world", "")).contains("|"):
			its[file] = str(zeniths[file]["world"]).get_slice("|", 0)
	var out := {}
	for file: String in its:
		var mine: bool = _key(its[file]) == _key(path)
		if mine or FileAccess.file_exists(its[file]):
			out[file] = mine
	return out


static var _marks := {}  # path|size|time -> the world's mark


## False when both say of which world they are and it isn't one: the save has the name of another that is gone.
static func _same_world(a: String, b: String) -> bool:
	var marks := [_mark(a), _mark(b)]
	return marks[0] == marks[1] or marks.has("")


## What says of which world a save is, "" for an old one.
static func _mark(path: String) -> String:
	var id := path + "|" + _stamp(path)
	if not _marks.has(id):
		if _marks.size() > MOST_FOUND:
			_marks.clear()
		_marks[id] = str(((load("res://scripts/core/worlds.gd") as GDScript).call("look_into", path) as Array)[0])  # (not there at the start)
	return _marks[id]


## Copies a backup to Zenith's saves under a name nothing has yet, so no world is written over: the new world's path, or
## "" (`error` says why). The backup stays.
func restore(backup_path: String) -> String:
	error = _not_now(backup_path)
	if error != "":
		return ""
	var of := backups().filter(func(b: Dictionary) -> bool: return Installs.same_path(str(b["path"]), backup_path))
	if of.is_empty():
		error = "This backup isn't there any more."
		return ""
	var into := Moved.home(app, zenith_dir())
	error = Moved.HALF if Moved.unfinished(app, into.path_join("a.zip")) else folder_problem() if into == zenith_dir() else ""
	if error != "":
		return ""
	var name := str(of[0]["name"])
	var to := str(await _work(_copy_new.bind(backup_path, into, _title({"name": name, "path": ""}, {}) if is_autosave_name(name) else usable(name))))
	if to == "":
		error = "The backup couldn't be copied. Check that it is still there and that the disk has room."
		return ""
	_note_copy(to)
	changed.emit()
	return to


## `before_mods`: made before the mods of its world are changed. The newest of those of each save is never thinned out.
func backup(path: String, before_mods := false) -> String:
	var no := _not_now(path)
	if no != "":
		return no
	var stamp := Time.get_datetime_string_from_system(false, true).left(16).replace(":", "-")
	var to := str(await _work(_copy_new.bind(path, backups_dir(), "%s %s" % [path.get_file().get_basename(), stamp])))
	if to == "":
		return "The backup couldn't be written. Check that the save is still there and that the disk has room."
	var made := _noted("backups")
	for name: String in made.keys():
		if not FileAccess.file_exists(backups_dir().path_join(name)):
			made.erase(name)
	# After every other, also when the clock was set back since.
	var at := int(Time.get_unix_time_from_system())
	for b: Dictionary in backups():
		if str(b["path"]) != to:
			at = maxi(at, int(b["made"]) + 1)
	for name: String in made:
		if made[name] is Dictionary:
			at = maxi(at, int(made[name].get("at", 0)) + 1)
	made[to.get_file()] = {"is": _stamp(to), "of": _key(path), "at": at}
	if before_mods:
		made[to.get_file()]["mods"] = true
	(app.get("config") as Object).call("set_value", "worlds", "backups", made)
	await thin_backups(to)
	return ""


static func _stamp(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	return "%d|%d" % [FileAccess.get_size(path), FileAccess.get_modified_time(path)]


## One backup to the recycle bin: "", bin.gd NONE when there is none for it (then it is still there), or why not. `for_good`: deletes it,
## for a player who was asked just that.
func remove_backup(path: String, for_good := false) -> String:
	var no := _not_now(path)
	if no == "" and bool((app.get("game") as Object).call("running")):
		no = "Close Zenith first: it may be using its backups."
	if no != "":
		return no
	if not backups().any(func(b: Dictionary) -> bool: return Installs.same_path(str(b["path"]), path)):
		return "This backup isn't there any more."
	if for_good:
		return "" if DirAccess.remove_absolute(path) == OK else "The backup couldn't be deleted. Close the programs that use it and try again."
	return await _work(Callable(load(BIN) as GDScript, "put").bind(path))


func keep_backups() -> int:
	return maxi(0, int((app.get("config") as Object).call("get_value", "worlds", "keep_backups")))


func set_keep_backups(limit: int) -> void:
	no_bin = false
	(app.get("config") as Object).call("set_value", "worlds", "keep_backups", limit)


## The names of the backups that are the only copy from before Zenith first wrote to a save of Factorio's: never thinned out.
## null when Zenith's notes about that can't be read.
static func first_backups() -> Variant:
	var out := {}
	var made: Variant = _notes(backups_dir().path_join(ZENITHS_BACKUPS), "made")
	var worlds: Variant = _notes(Paths.zenith_user_dir().path_join("save-choices.json"), "worlds")
	if made == null or worlds == null:
		return null
	for name: String in made:
		if not made[name] is Dictionary or not made[name].get("first") is bool or bool(made[name]["first"]):
			out[name] = true
	for key: String in worlds:
		if worlds[key] is Dictionary and str(worlds[key].get("kept", "")) != "":
			out[str(worlds[key]["kept"]).get_file()] = true
	return out


## The dictionary `key` of a file of Zenith's: {} without the file, null when it is damaged.
static func _notes(file: String, key: String) -> Variant:
	if not FileAccess.file_exists(file):
		return {}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(file)) != OK or not json.data is Dictionary:
		return null
	var of: Variant = (json.data as Dictionary).get(key, {})
	return of if of is Dictionary else null


## The backups that are too many when `limit` of each save are kept, 0 for all. Only those the launcher or Zenith itself made and
## that are as they were made. Anything else in the folder can be all there is of a world: Zenith puts what it found of a save
## that was cut off there too. `spare`: one that was made just now.
func over_limit(limit: int, spare := "") -> Array:
	if limit <= 0:
		return []
	return await _work(_over_limit.bind(limit, backups(), _noted("backups"), spare, int(Time.get_unix_time_from_system())))


## Each save file has its own count, as Zenith counts too: the same world can lie in two folders by the same name. When one of
## a save's backups is from later than `now`, the clock was changed and the dates don't say which is older: all of them stay.
static func _over_limit(limit: int, all: Array, own: Dictionary, spare: String, now: int) -> Array:
	var firsts: Variant = first_backups()
	var zeniths: Variant = _notes(backups_dir().path_join(ZENITHS_BACKUPS), "made")
	if firsts == null or zeniths == null or Moved.read_moves() == null:
		return []
	var look := load("res://scripts/core/worlds.gd") as GDScript  # (not there at the start)
	var by_save := {}  # save and world -> [[when, its place in `all`, path]]
	for i in all.size():
		var b: Dictionary = all[i]
		var path := str(b["path"])
		var file := path.get_file()
		var made: Variant = zeniths.get(file)
		var mine: Variant = own.get(file)
		var save := ""
		var at := int(b["made"])
		if mine is Dictionary and str(mine.get("is", "")) == _stamp(path):
			save = str(mine.get("of", ""))
			at = maxi(at, int(mine.get("at", 0)))
		elif made is Dictionary and int(made.get("size", -1)) == int(b["size"]) and str(made.get("world", "")).contains("|"):
			save = _key(str(made["world"]).get_slice("|", 0))
		if save == "" or firsts.has(file):
			continue
		var mark := str((look.call("look_into", path) as Array)[0])
		if mark == "":
			continue
		var of := save + "|" + mark
		if not by_save.has(of):
			by_save[of] = []
		(by_save[of] as Array).append([at, i, path, mine is Dictionary and mine.get("mods") is bool and bool(mine["mods"])])
	var out: Array = []
	for its: Array in by_save.values():
		if its.any(func(b: Array) -> bool: return int(b[0]) > now + SOON):
			continue
		its.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0] if a[0] != b[0] else a[1] < b[1])
		var before_mods := its.filter(func(b: Array) -> bool: return b[3])
		for b: Array in its.slice(limit):
			if str(b[2]) != spare and (before_mods.is_empty() or b != before_mods[0]):
				out.append(b[2])
	return out


## Puts those in the recycle bin; how many. Not while Zenith runs, which has a list of its own: once it has ended. Where there is no
## bin they stay (`no_bin`), and it isn't tried again until the launcher is started again or the limit is set.
func thin_backups(spare := "") -> int:
	if no_bin or keep_backups() <= 0 or _not_now("") != "" or bool((app.get("game") as Object).call("running")):
		return 0
	var gone := 0
	for path: String in await over_limit(keep_backups(), spare):
		var bin := load(BIN) as GDScript
		var why := str(await _work(Callable(bin, "put").bind(path)))
		gone += int(why == "")
		if why == str(bin.get("NONE")):
			no_bin = true
			break
	return gone


func duplicate(path: String) -> String:
	var no := _refuse(path)
	if no != "":
		return no
	var name := path.get_file().get_basename()
	if is_autosave_name(name):
		name = clean_name(_title({"name": name, "path": path, "size": FileAccess.get_size(path)}, _origins()))
	var to := str(await _work(_copy_new.bind(path, path.get_base_dir(), name + " copy")))
	if to == "":
		return "The copy couldn't be written. Check that the disk has room."
	_note_copy(to)
	changed.emit()
	return ""


func rename(path: String, name: String) -> String:
	var no := _refuse(path)
	if no != "":
		return no
	no = InPlace.waits(app, path)
	if no != "":
		return no
	var clean := clean_name(name)
	no = name_problem(clean)
	if no != "":
		return no
	var to := path.get_base_dir().path_join(clean + ".zip")
	if to == path:
		return ""
	if InPlace.taken(to.get_base_dir(), clean) and (_key(to) != _key(path) or Paths.is_taken(path, to)):
		return "There is a world named %s already. Choose another name." % clean
	const KEEPS := "What Zenith remembers of this world couldn't be %s, so it keeps its name. Close the programs that use Zenith's folder and try again."
	_end_rename()
	if not _renaming().is_empty() or (Moved.has(app, path) and not Moved.readable()):
		return KEEPS % "read" + " If it stays so, open Zenith once."
	if _key(to) != _key(path):  # of one that is gone
		_note("copies", to, 0)
		_note("played", to, 0)
	_ending = true  # (whoever reads the list meanwhile, because a setting has changed, mustn't end it)
	_begin_rename(path, to)
	var why := ""
	if not Paths.give_name(path, to):
		why = "The save couldn't be renamed. Close the programs that use it and try again."
	elif not _renamed(path, to):
		why = KEEPS % "written"
		if not Paths.give_name(to, path):  # it has the new name: the rest is done as soon as it can be
			_ending = false
			changed.emit()
			return ""
	_set_renaming({})
	_ending = false
	if why == "":
		changed.emit()
	return why


## A rename is written down before it begins. A launcher that is stopped in the middle ends it at its next start, else nobody would know that
## the save with the new name is the one that was played last and has those backups.
func _begin_rename(from: String, to: String) -> void:
	_set_renaming({"from": from, "to": to, "is": _stamp(from), "mark": _mark(from)})


func _set_renaming(what: Dictionary) -> void:
	(app.get("config") as Object).call("set_value", "worlds", "renaming", what)


func _renaming() -> Dictionary:
	var what: Variant = (app.get("config") as Object).call("get_value", "worlds", "renaming")
	return what if what is Dictionary else {}


## Not while Zenith runs: then these notes are its own.
func _end_rename() -> void:
	var what := _renaming()
	if what.is_empty() or _ending or _not_now("") != "" or (app.get("game") != null and bool((app.get("game") as Object).call("running"))):
		return
	_ending = true
	var from := str(what.get("from", ""))
	var to := str(what.get("to", ""))
	var mark := str(what.get("mark", ""))  # by it a world is known that was played on since
	var it := func(path: String) -> bool: return FileAccess.file_exists(path) and (_stamp(path) == str(what.get("is", "-")) or (mark != "" and _mark(path) == mark))
	var done: bool = it.call(to) and (_key(from) == _key(to) or not it.call(from))
	if not done or _renamed(from, to):
		_set_renaming({})
	_ending = false


## What is known of a save goes with it to its new name; false when Zenith's part of that couldn't be written. Done twice it does no harm.
func _renamed(from: String, to: String) -> bool:
	if Moved.has(app, to) and not Moved.follow(from, to):
		return false
	_came(to)
	var config: Object = app.get("config")
	var old := _key(from)
	for what: String in ["copies", "played", "backups"]:
		var all := _noted(what).duplicate(true)
		var before := all.duplicate(true)
		if what == "backups":
			for b: Variant in all.values():
				if b is Dictionary and _key(str(b.get("of", ""))) == old:
					b["of"] = _key(to)
		elif all.has(old) and old != _key(to):
			all[_key(to)] = all[old]
			all.erase(old)
		if all != before:
			config.call("set_value", "worlds", what, all)
	if DirAccess.dir_exists_absolute(Paths.zenith_user_dir().path_join("world-mods")):  # what waits for this save
		(load("res://scripts/core/world_mods.gd") as GDScript).call("also", from, to)
	return true


## To the recycle bin; where there is none, or it is too small, the system deletes it for good.
func trash(path: String) -> String:
	var no := _refuse(path)
	if no != "":
		return no
	if (Content.trash(path) != "" if Content.trash_to != "" else OS.move_to_trash(path) != OK) or FileAccess.file_exists(path):
		return "The save couldn't be removed. Close the programs that use it and try again."
	_note("copies", path, 0)
	_note("played", path, 0)
	changed.emit()
	return ""


## Why nothing may be done with this file by anybody but Zenith, or "".
func _not_now(path: String) -> String:
	if InPlace.is_part(path):
		return InPlace.CAUGHT
	var game: Object = app.get("game")
	if game != null and bool(game.call("moving")):
		return InPlace.MOVING
	return Moved.HALF if path != "" and Moved.unfinished(app, path) else ""


func _refuse(path: String) -> String:
	var no := _not_now(path)
	if no != "":
		return no
	if folders().any(func(dir: String) -> bool: return Installs.is_under(path, dir)) and not is_zenith(path) and not is_factorios(path):
		return "This save is in a folder you added, and the launcher changes nothing in there."
	if not is_own(path):
		return "This is one of Factorio's own saves, which the launcher never changes."
	var game: Object = app.get("game")
	if game != null and bool(game.call("running")):
		return "Close Zenith first: this may be the world that is open."
	return ""


## A name usable as a file name, as Zenith cleans it: letters, digits, spaces and - _ . ( ).
static func clean_name(name: String) -> String:
	var out := ""
	for ch in name.strip_edges():
		if ch.is_valid_identifier() or ch.is_valid_int() or ch in " -_.()" or ch.unicode_at(0) > 127:
			out += ch
	out = out.strip_edges().trim_suffix(".zip").left(100).strip_edges()
	while out.to_utf8_buffer().size() > LONGEST:
		out = out.left(-1).strip_edges()
	while out.ends_with("."):  # Windows drops a dot at the end, and the file would have another name
		out = out.trim_suffix(".").strip_edges()
	return out


## Why a cleaned name can't be used, or "".
static func name_problem(clean: String) -> String:
	if clean == "":
		return "Write a name with letters or digits in it."
	if is_autosave_name(clean):
		return "Names that begin with _autosave are kept for autosaves, which are written over. Choose another name."
	if _is_windows_own(clean):
		return "Windows keeps that name for itself. Choose another name."
	if InPlace.half_written(clean + ".zip"):  # Zenith's own words (client/scripts/menu/save_files.gd name_problem())
		return "Factorio uses names that end in .tmp or .bak while it saves. Choose another name."
	return ""


static func _is_windows_own(name: String) -> bool:
	return RegEx.create_from_string("(?i)^(con|prn|aux|nul|com\\d|lpt\\d)(\\..*)?$").search(name) != null


## The name for a copy of a save called `name`: Zenith and Factorio take one that ends in .tmp or .bak for half a save, and one
## from Linux can have a name that Windows keeps for itself.
static func usable(name: String) -> String:
	if _is_windows_own(name):
		name = "_" + name
	return name + "_" if InPlace.half_written(name + ".zip") else name


static func is_autosave_name(name: String) -> bool:
	return name.strip_edges().to_lower().begins_with("_autosave")
