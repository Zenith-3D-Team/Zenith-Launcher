extends RefCounted
## What addons.gd and packs.gd share: versions, looking into a zip before it is used, fetching one, the recycle bin.

const Paths := preload("res://scripts/core/paths.gd")
const Work := preload("res://scripts/core/work.gd")
const ZenithSettings := preload("res://scripts/core/zenith_settings.gd")

const MAX_FILES := 20000
const MAX_MANIFEST := 1024 * 1024  # of a JSON file in a zip, unpacked
const ID_CHARS := "abcdefghijklmnopqrstuvwxyz0123456789-_"
## Smaller files are never compared with Factorio's: a blank picture matches by chance (Zenith's pack_check.gd).
const MIN_COPY := 1024
const RUNNING := "Zenith is running. Close it first: it keeps its settings while it runs and would undo the change."
const BAD_SETTINGS := ZenithSettings.DAMAGED
## What fetch() says when the download itself failed; main.gd has already told the player then.
const NOT_FETCHED := "The download didn't finish"

## Tests: a folder things are moved to instead of the recycle bin.
static var trash_to := ""
## Tests: whatever lies in this folder can't be moved away, as on a read-only place.
static var stuck := ""


# --- versions and ids ------------------------------------------------------------------------------------------------

## -1, 0 or 1, as Zenith compares them ("1.10.0" > "1.9.2"); "4-dev" counts as 4.
static func compare_versions(a: String, b: String) -> int:
	var pa := a.trim_prefix("v").split(".")
	var pb := b.trim_prefix("v").split(".")
	for i in maxi(pa.size(), pb.size()):
		var x := _number(pa[i]) if i < pa.size() else 0
		var y := _number(pb[i]) if i < pb.size() else 0
		if x != y:
			return 1 if x > y else -1
	return 0


static func _number(part: String) -> int:
	var digits := ""
	for c in part:
		if not c.is_valid_int():
			break
		digits += c
	return int(digits)


static func valid_id(id: String) -> bool:
	if id == "" or id.length() > 64:
		return false
	for c in id:
		if not ID_CHARS.contains(c):
			return false
	return true


## Whether a file is named as a release's zip of `id`: <id>_<version>.zip. One of any other name can be the player's own work.
static func is_release_file(file: String, id: String) -> bool:
	return RegEx.create_from_string("^(.+)_\\d+(\\.\\d+){1,3}\\.zip$").sub(file.to_lower(), "$1") == id.to_lower()


## Zenith takes - and _ for the same in an add-on's id.
static func same_id(a: String, b: String) -> bool:
	return a.replace("-", "_") == b.replace("-", "_")


# --- zips ------------------------------------------------------------------------------------------------------------

## Why the names in a zip aren't safe to unpack, or "". Zenith skips such a file; here the whole zip is refused, since
## nobody writes one by accident.
static func names_problem(files: PackedStringArray) -> String:
	if files.size() > MAX_FILES:
		return "it holds more than %d files" % MAX_FILES
	for f in files:
		if f.begins_with("/") or f.contains("\\") or f.contains(":"):
			return "it holds a file with an unsafe name (%s)" % f.left(80)
		for part in f.trim_suffix("/").split("/"):
			if part in ["", ".", ".."]:
				return "it holds a file with an unsafe name (%s)" % f.left(80)
	return ""


## The path of a manifest at the zip's top or one folder down (the one nearest the top), or "".
static func manifest_path(files: PackedStringArray, wanted: String, any_case := false) -> String:
	var found := ""
	for f in files:
		var name := f.get_file().to_lower() if any_case else f.get_file()
		if name == wanted and f.count("/") <= 1 and (found == "" or f.length() < found.length()):
			found = f
	return found


static func parse(text: String) -> Dictionary:
	var json := JSON.new()  # an instance: a broken file is said here, not as an engine error
	if text == "" or json.parse(text) != OK or not json.data is Dictionary:
		return {}
	return json.data


## A zip's {files, manifest_path, manifest, problem}.
static func read_zip(path: String, wanted: String, any_case := false) -> Dictionary:
	var out := {"files": PackedStringArray(), "manifest_path": "", "manifest": {}, "problem": ""}
	var zip := ZIPReader.new()
	if zip.open(path) != OK:
		out["problem"] = "the zip can't be read (broken or not a zip)"
		return out
	var files := zip.get_files()
	out["files"] = files
	var at := manifest_path(files, wanted, any_case)
	out["manifest_path"] = at
	if at != "" and not small(path, at, MAX_MANIFEST):
		out["problem"] = "its %s is far too large" % at.get_file()
	elif at != "":
		out["manifest"] = parse(zip.read_file(at).get_string_from_utf8())
	zip.close()
	return out



## One JSON file of a zip, {} when it isn't there or can't be read.
static func zip_json(path: String, file: String) -> Dictionary:
	var zip := ZIPReader.new()
	if zip.open(path) != OK:
		return {}
	var out := parse(zip.read_file(file).get_string_from_utf8()) if zip.file_exists(file) and small(path, file, MAX_MANIFEST) else {}
	zip.close()
	return out


## Whether a file of a zip takes at most `most` bytes unpacked, by the zip's list at its end: ZIPReader makes room for
## whatever it claims. model_catalog.gd's zip_sizes() reads the same, but loading it would hold up the start.
static func small(path: String, file: String, most: int) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() < 22:
		return false
	var tail := mini(f.get_length(), 65557)
	f.seek(f.get_length() - tail)
	var end := f.get_buffer(tail)
	var at := tail - 22
	while at >= 0 and end.decode_u32(at) != 0x06054b50:
		at -= 1
	if at < 0 or end.decode_u32(at + 12) > mini(f.get_length(), 64 * 1024 * 1024):
		return false
	f.seek(end.decode_u32(at + 16))
	var list := f.get_buffer(end.decode_u32(at + 12))
	var name := file.to_utf8_buffer()
	var found := false
	var here := 0
	while here + 46 <= list.size() and list.decode_u32(here) == 0x02014b50:
		var chars := list.decode_u16(here + 28)
		if chars == name.size() and list.slice(here + 46, here + 46 + chars) == name:
			if list.decode_u32(here + 24) > most:
				return false  # every one of that name: nobody says which is read
			found = true
		here += 46 + chars + list.decode_u16(here + 30) + list.decode_u16(here + 32)
	return found


## Paths in the pack that are byte-for-byte copies of files in Factorio's data folder. On a worker: it reads the whole
## zip, and lists the install. The rule is Zenith's (client/scripts/world/pack_check.gd): one copy refuses the pack.
static func find_copies(zip_path: String, data: String) -> PackedStringArray:
	var out := PackedStringArray()
	var zip := ZIPReader.new()
	if data == "" or zip.open(zip_path) != OK:
		return out
	var sizes := {}
	_size_walk(data, sizes)
	var hashes := {}
	for f in zip.get_files():
		if f.ends_with("/"):
			continue
		var bytes := zip.read_file(f)
		if bytes.size() < MIN_COPY or not sizes.has(bytes.size()):
			continue
		var h := HashingContext.new()
		h.start(HashingContext.HASH_SHA256)
		h.update(bytes)
		var mine := h.finish().hex_encode()
		for there: String in sizes[bytes.size()]:
			if not hashes.has(there):
				hashes[there] = FileAccess.get_sha256(there)
			if str(hashes[there]) == mine:
				out.append(f)
				break
	zip.close()
	return out


static func _size_walk(dir: String, sizes: Dictionary) -> void:
	for f in DirAccess.get_files_at(dir):
		var path := dir.path_join(f)
		var size := FileAccess.get_size(path)
		if size >= MIN_COPY:
			if not sizes.has(size):
				sizes[size] = []
			(sizes[size] as Array).append(path)
	for sub in DirAccess.get_directories_at(dir):
		_size_walk(dir.path_join(sub), sizes)


## Work.done(), for the scripts that have this one. `_node` is who asks; it may be gone when the answer comes.
static func off_thread(_node: Node, work: Callable) -> Variant:
	return await Work.done(work)


## Downloads an entry's chosen version into the cache, checked by its SHA-256. ["" or why not, the file].
static func fetch(net: Node, entry: Dictionary) -> Array:
	var latest: Dictionary = entry.get("latest", {})
	if latest.is_empty():
		var why := str(entry.get("why", ""))
		return [why if why != "" else "No version of %s fits your Zenith." % str(entry["name"]), ""]
	var file := Paths.cache_dir().path_join("downloads").path_join("%s_%s.zip" % [str(entry["id"]), str(latest["version"])])
	var job: RefCounted = net.call("download", str(latest["url"]), file, int(latest["size"]), str(latest["sha256"]),
		"%s %s" % [str(entry["name"]), str(latest["version"])])
	if bool(job.call("active")):
		await Signal(job, "finished")
	if str(job.get("state")) == "done":
		return ["", file]
	if str(job.get("state")) == "cancelled":
		return [NOT_FETCHED + ": you stopped it.", ""]
	return [NOT_FETCHED + ": %s." % str(job.get("error")), ""]


# --- files -----------------------------------------------------------------------------------------------------------

## A checked download into its place; the file that was there goes to the recycle bin. "" or why not. The new one is
## brought beside it whole first (Zenith reads no .part), so when that fails, a full disk say, the old one still works.
static func put(from: String, to: String) -> String:
	var no := "It can't be written to %s. Is the disk full, or the folder read-only?" % to.get_base_dir()
	var part := to + ".part"
	DirAccess.make_dir_recursive_absolute(to.get_base_dir())
	if DirAccess.rename_absolute(from, part) != OK:
		if not Paths.copy_file(from, part):  # another drive
			return no
		DirAccess.remove_absolute(from)
	if FileAccess.file_exists(to):
		var stuck := trash(to)
		if stuck != "":
			DirAccess.remove_absolute(part)
			return stuck
	if not Paths.replace_file(part, to):
		DirAccess.remove_absolute(part)
		return no
	return ""


## Into the recycle bin, or gone for good where there is none (Ui.BIN_NOTE). "" or why not. A link, or a folder with one in it, is left alone: what it points at isn't ours.
static func trash(path: String) -> String:
	if _has_link(path):
		return "%s is a link, or holds one, so the launcher leaves it alone. Remove it yourself." % path
	if stuck != "" and path.begins_with(stuck):
		return "%s can't be moved." % path
	if trash_to != "":
		DirAccess.make_dir_recursive_absolute(trash_to)
		return "" if DirAccess.rename_absolute(path, trash_to.path_join("%d_%s" % [Time.get_ticks_usec(), path.get_file()])) == OK \
			else "%s can't be moved." % path
	if OS.move_to_trash(path) != OK:
		return "%s can't be moved to the recycle bin. Is it open in another program?" % path
	return ""


static func _has_link(path: String) -> bool:
	var parent := DirAccess.open(path.get_base_dir())
	if parent != null and parent.is_link(path):
		return true
	if DirAccess.dir_exists_absolute(path):
		for sub in DirAccess.get_directories_at(path):
			if _has_link(path.path_join(sub)):
				return true
	return false
