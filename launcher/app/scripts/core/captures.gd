extends RefCounted
## Zenith's screenshots and the recordings of its Cinematic camera add-on: where they are, what there is, and their small
## pictures. Nothing is ever written into those folders, and nothing in them that leads elsewhere, a link or a junction,
## is followed. All but folders() and trash() is for a worker.
##
## One of them is {kind, path, name, world, modified, size, files, stamp, own}: kind "screenshot" or "recording"; `path` its
## file, or a recording's folder with `files` in it; `size` -1 for a recording, whose files look() adds up; `stamp` changes
## with what is in it; `own`: it is in one of Zenith's folders, not in one that the player set.

const Paths := preload("res://scripts/core/paths.gd")
const Content := preload("res://scripts/core/content.gd")
const Picture := preload("res://scripts/core/picture.gd")
const Recording := preload("res://scripts/core/recording.gd")
const Settings := preload("res://scripts/core/addon_settings.gd")

const ADDON := "cinematic-camera"
const SHOT := "(?i)^zenith-\\d+\\.png$"
const STAMP := "^(\\d{4}-\\d\\d-\\d\\d)_(\\d\\d)-(\\d\\d)-(\\d\\d)$"
const MOST := 20000  # screenshots, and folders that are looked into for recordings
const SMALL := Vector2i(400, 225)  # a kept picture at most
const KEPT := 600  # files in the cache, about 20 KB each


# --- where they are --------------------------------------------------------------------------------------------------

## {own: Zenith's folders for screenshots, now and before it had its own in Pictures; set: the one the add-on was given, ""
## without; recordings: [where they go now, where they go when nothing is set]}. `zenith`: zenith_settings.gd.
static func folders(zenith: Object) -> Dictionary:
	var user := Paths.zenith_user_dir()
	var own: Array = [user.path_join("screenshots")]
	if Paths.pictures_dir() != "":
		own.push_front(Paths.pictures_dir().path_join("Zenith"))
	var recordings: Array = [user.path_join("addons-data").path_join(ADDON).path_join("recordings")]
	var section := Settings.section(ADDON)
	var set_shots := _place(str(zenith.call("get_value", section, "screenshot_folder", "")))
	var set_recordings := _place(str(zenith.call("get_value", section, "rec_folder", "")))
	if set_recordings != "" and not _has(recordings, set_recordings):
		recordings.push_front(set_recordings)
	return {"own": own, "set": "" if _has(own, set_shots) else set_shots, "recordings": recordings}


## A folder as the add-on's settings name it: inside Zenith's user folder unless it is a whole path.
static func _place(said: String) -> String:
	said = said.strip_edges().replace("\\", "/")
	if said == "":
		return ""
	if said.begins_with("user://") or said.is_relative_path():
		said = Paths.zenith_user_dir().path_join(said.trim_prefix("user://"))
	return said.simplify_path()


static func _key(path: String) -> String:
	path = path.replace("\\", "/").trim_prefix("//?/").simplify_path().trim_suffix("/")
	return path.to_lower() if OS.get_name() == "Windows" else path


static func _has(all: Array, dir: String) -> bool:
	return all.any(func(d: String) -> bool: return _key(d) == _key(dir))


## The folder that a new screenshot goes to, or "recording"; one of the others while that isn't there, "" without any.
static func folder_now(kind: String, where: Dictionary) -> String:
	var all: Array = where["recordings"] if kind == "recording" else ([where["set"]] if where["set"] != "" else []) + where["own"]
	for dir: String in all:
		if DirAccess.dir_exists_absolute(dir):
			return dir
	return ""


# --- what there is ---------------------------------------------------------------------------------------------------

## All of them, the newest first.
static func list(where: Dictionary) -> Array:
	var out: Array = []
	for dir: String in where["own"]:
		_shots(dir, null, out)
	if where["set"] != "":  # it can be any folder of the player's: only what Zenith named is Zenith's
		_shots(where["set"], RegEx.create_from_string(SHOT), out)
	var looked: Array = [0]
	var all: Array = where["recordings"]
	for i in all.size():
		_recordings(all[i], i == all.size() - 1, out, looked)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["modified"]) > int(b["modified"]) if a["modified"] != b["modified"] else str(a["path"]).naturalnocasecmp_to(str(b["path"])) > 0)
	return out


static func _open(path: String) -> DirAccess:
	var d := DirAccess.open(path) if DirAccess.dir_exists_absolute(path) else null
	if d != null:
		d.include_hidden = true
	return d


## A file in OneDrive is marked like a link too, on Windows, but leads to its own place.
static func _is_link(d: DirAccess, dir: String, name: String) -> bool:
	if not d.is_link(dir.path_join(name)):
		return false
	return OS.get_name() != "Windows" or _key(d.read_link(dir.path_join(name))) != _key(d.read_link(dir).path_join(name))


static func _shots(dir: String, only: RegEx, out: Array) -> void:
	var d := _open(dir)
	for f in d.get_files() if d != null else PackedStringArray():
		if out.size() >= MOST:
			return
		if f.get_extension().to_lower() != "png" or f.begins_with(".") or only != null and only.search(f) == null or _is_link(d, dir, f):
			continue
		var path := dir.path_join(f)
		var modified := FileAccess.get_modified_time(path)
		var size := FileAccess.get_size(path)
		out.append({"kind": "screenshot", "path": path, "name": f.get_basename(), "world": "", "modified": modified, "size": size,
			"files": PackedStringArray(), "stamp": _stamp(path, PackedStringArray()), "own": only == null})


static func _stamp(path: String, files: PackedStringArray) -> String:
	var last := path if files.is_empty() else path.path_join(files[-1])
	return "%s|%d|%d|%d" % [path, files.size(), FileAccess.get_modified_time(last), FileAccess.get_size(last)]


## <the folder>/<world>/<day and time>/. A folder that the player set can hold numbered pictures of other programs too: there
## only what has the add-on's own kind of name is a recording.
static func _recordings(dir: String, own: bool, out: Array, looked: Array) -> void:
	var named := RegEx.create_from_string(STAMP)
	var d := _open(dir)
	for world in d.get_directories() if d != null else PackedStringArray():
		if _is_link(d, dir, world):
			continue
		var in_world := _open(dir.path_join(world))
		for one in in_world.get_directories() if in_world != null else PackedStringArray():
			looked[0] += 1
			if looked[0] > MOST:
				return
			var path := dir.path_join(world).path_join(one)
			if not own and named.search(one) == null or _is_link(in_world, dir.path_join(world), one):
				continue
			var inside := _open(path)
			var files := Recording.files_of(inside.get_files()) if inside != null else PackedStringArray()
			if files.is_empty() or _is_link(inside, path, files[0]):
				continue
			out.append({"kind": "recording", "path": path, "name": one, "world": world, "modified": _began(one, path.path_join(files[0])), "size": -1,
				"files": files, "stamp": _stamp(path, files), "own": own})


## The folder's name is the player's clock; a renamed one goes by its first file.
static func _began(name: String, first: String) -> int:
	var m := RegEx.create_from_string(STAMP).search(name)
	if m == null:
		return FileAccess.get_modified_time(first)
	var clock := Time.get_unix_time_from_datetime_string("%sT%s:%s:%s" % [m.get_string(1), m.get_string(2), m.get_string(3), m.get_string(4)])
	return clock - int(Time.get_time_zone_from_system().get("bias", 0)) * 60


# --- one of them -----------------------------------------------------------------------------------------------------

## What the list says of one, with its small picture (null when it can't be shown): {picture, pixels, seconds, size}.
static func look(item: Dictionary) -> Dictionary:
	var out := {"picture": null, "pixels": Vector2i.ZERO, "seconds": 0.0, "size": item["size"]}
	var film: Recording = null
	if item["kind"] == "recording":
		film = open(item)
		out["pixels"] = film.pixels
		out["seconds"] = film.seconds()
		out["size"] = film.bytes
	else:
		out["pixels"] = Picture.size_of(item["path"])
	var file := _folder().path_join(str(item["stamp"]).sha256_text().left(32) + ".jpg")
	if FileAccess.file_exists(file):
		out["picture"] = Picture.of_file(file, SMALL)
	if out["picture"] == null:
		out["picture"] = film.frame(0, SMALL) if film != null else Picture.of_file(item["path"], SMALL)
		if out["picture"] != null:
			_keep(file, out["picture"])
	return out


static func open(item: Dictionary) -> Recording:
	return Recording.open(item["path"], item["files"])


static func _folder() -> String:
	return Paths.cache_dir().path_join("captures")


## Of too many, the oldest tenth goes.
static func _keep(file: String, img: Image) -> void:
	DirAccess.make_dir_recursive_absolute(_folder())
	var files := Array(DirAccess.get_files_at(_folder())).map(func(f: String) -> String: return _folder().path_join(f))
	if files.size() >= KEPT:
		files.sort_custom(func(a: String, b: String) -> bool: return FileAccess.get_modified_time(a) < FileAccess.get_modified_time(b))
		for f: String in files.slice(0, files.size() - KEPT * 9 / 10):
			DirAccess.remove_absolute(f)
	img.save_jpg(file, 0.85)


# --- deleting --------------------------------------------------------------------------------------------------------

## Into the recycle bin, or gone for good where there is none (Ui.BIN_NOTE). "" or why not. A recording is its whole folder,
## and only one that holds nothing else. What has changed since the player was asked isn't what they were asked about: Zenith
## gives the name of a deleted screenshot to the next one. On a worker: a recording can have thousands of files.
static func trash(item: Dictionary, zenith_runs: bool) -> String:
	var path := str(item["path"])
	var parent := _open(path.get_base_dir())
	if parent == null or not (parent.file_exists(path) or parent.dir_exists(path)):
		return "It isn't there any more."
	if _is_link(parent, path.get_base_dir(), path.get_file()):
		return "%s is a link, so the launcher leaves it alone. Remove it yourself." % path
	if not item.get("own", false) and RegEx.create_from_string(STAMP if item["kind"] == "recording" else SHOT).search(path.get_file()) == null:
		return "%s doesn't have a name that Zenith gives, so the launcher leaves it alone. Remove it yourself." % path
	var inside := _open(path) if item["kind"] == "recording" else null
	if str(item.get("stamp", "")) != _stamp(path, Recording.files_of(inside.get_files()) if inside != null else PackedStringArray()):
		return "It has changed since you looked at it, so it was left as it is."
	if item["kind"] == "recording":
		if zenith_runs:
			return "Close Zenith first: it may still be recording this."
		var other := _not_its_own(path)
		if other != "":
			return "The folder also holds %s, which isn't the recording's. Take that out first: Show in folder opens it." % other
	if Content.trash_to != "":
		return Content.trash(path)
	if OS.move_to_trash(path) != OK or FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path):
		return "%s can't be moved to the recycle bin. Close the programs that use it and try again." % path.get_file()
	return ""


## What a recording's folder has besides the recording, hidden files too; "" when nothing.
static func _not_its_own(path: String) -> String:
	var d := _open(path)
	for sub in d.get_directories():
		return sub
	var part := RegEx.create_from_string(Recording.PART)
	var frame := RegEx.create_from_string(Recording.FRAME)
	for f in d.get_files():
		if part.search(f) == null and frame.search(f) == null or _is_link(d, path, f):
			return f
	return ""
