extends RefCounted
## Reads the plain files in a Godot pack (a version's Zenith.pck) without loading the pack: its list once, then a file by
## its place and size. Mounting it with load_resource_pack would put Zenith's scripts and settings over the launcher's.
##
## Every number in the file is checked before it is used: a damaged one is `problem`, never a crash or a huge
## allocation. Encrypted files, removals and patches are left out. Safe on a worker: read() opens the file itself.

const MAGIC := 0x43504447  # "GDPC"
const OLDEST := 2
const NEWEST := 4
const MAX_FILES := 200000
const MAX_PATH := 4096
## The least an entry of the list takes: the path's length, its place, size, MD5 and flags.
const ENTRY := 40
const DIR_ENCRYPTED := 1
const DIR_BUNDLE := 4
const FILE_UNREADABLE := 1 | 2 | 4  # encrypted, removed, a patch of another pack's
const DAMAGED := "it is damaged"

var file := ""
var problem := ""
var files := {}  # path without res:// -> [where it starts, its size]


## Reads the list. False and `problem` when it isn't a pack this can read.
func open(path: String) -> bool:
	file = path
	files = {}
	problem = _read_list()
	if problem != "":
		files = {}
	return problem == ""


func _read_list() -> String:
	var f := FileAccess.open(file, FileAccess.READ)
	if f == null:
		return "it can't be opened"
	var length := f.get_length()
	if length < 100 or f.get_32() != MAGIC:
		return "it isn't a Godot pack"
	var version := f.get_32()
	if version < OLDEST or version > NEWEST:
		return "its format (%d) is one the launcher doesn't know" % version
	f.seek(20)  # past the engine's version
	var flags := f.get_32()
	if flags & (DIR_ENCRYPTED | DIR_BUNDLE):
		return "it is encrypted or split"
	var base := f.get_64()
	var list := f.get_64() if version >= 3 else 96
	if base < 0 or base > length or list < 0 or list > length - 4:
		return DAMAGED
	f.seek(list)
	var count := f.get_32()
	if count > MAX_FILES or count > (length - list) / ENTRY:
		return DAMAGED
	for i in count:
		if f.get_position() > length - ENTRY:
			return DAMAGED
		var chars := f.get_32()
		if chars > MAX_PATH or chars > length - f.get_position() - ENTRY + 4:
			return DAMAGED
		var name := f.get_buffer(chars).get_string_from_utf8().trim_prefix("res://")
		var at := f.get_64()
		var size := f.get_64()
		f.seek(f.get_position() + 16)
		if f.get_32() & FILE_UNREADABLE:
			continue
		if at < 0 or size < 0 or at > length - base or size > length - base - at:
			return DAMAGED
		files[name] = [base + at, size]
	return ""


func has(name: String) -> bool:
	return files.has(name)


## A file's bytes; none when it isn't there or is larger than `most`.
func read(name: String, most := 64 * 1024 * 1024) -> PackedByteArray:
	var place: Array = files.get(name, [])
	if place.is_empty() or int(place[1]) > most:
		return PackedByteArray()
	var f := FileAccess.open(file, FileAccess.READ)
	if f == null or int(place[0]) + int(place[1]) > f.get_length():
		return PackedByteArray()
	f.seek(int(place[0]))
	return f.get_buffer(int(place[1]))


func json(name: String) -> Dictionary:
	var j := JSON.new()
	var bytes := read(name)
	return j.data if not bytes.is_empty() and j.parse(bytes.get_string_from_utf8()) == OK and j.data is Dictionary else {}


## The names under a folder ("a/b/"), with it cut off.
func under(folder: String) -> PackedStringArray:
	var out := PackedStringArray()
	for name: String in files:
		if name.begins_with(folder):
			out.append(name.trim_prefix(folder))
	return out


## A version's pack, "" when there is none: beside the program, or inside the .app.
static func find(dir: String) -> String:
	if FileAccess.file_exists(dir.path_join("Zenith.pck")):
		return dir.path_join("Zenith.pck")
	for sub in DirAccess.get_directories_at(dir):
		if sub.ends_with(".app"):
			var inside := dir.path_join(sub).path_join("Contents/Resources")
			for f in DirAccess.get_files_at(inside):
				if f.ends_with(".pck"):
					return inside.path_join(f)
	return ""
