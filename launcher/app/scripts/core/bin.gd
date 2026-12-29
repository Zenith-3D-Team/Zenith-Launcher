extends RefCounted
## One file to the recycle bin, and only there. Windows deletes a file for good, and says nothing, where a drive has no bin, the
## file doesn't fit in it or the player switched it off (Godot's OS.move_to_trash() asks for no word about that). So a copy stands
## by until the file was seen in the bin, and takes its place when it wasn't. Linux says so itself: nothing is deleted there.
## For a worker: a copy of a large file takes a while.

const Content := preload("res://scripts/core/content.gd")
const Installs := preload("res://scripts/core/installs.gd")
const Paths := preload("res://scripts/core/paths.gd")

const NONE := "no recycle bin"  # put()'s answer: the file is where it was
const STANDS_BY := ".zenith-kept"  # and the launcher's process number. No ".zip" at its end: nobody takes it for a save
const HEAD := 28  # bytes of a bin's note before the path, in Windows 10 and later; 24 before that
const MOST_NOTES := 20000

## For tests: a drive without a bin.
static var none := false
static var between := Callable()  # called where the copy stands by and the file is still there, and where it is gone


## "" once it is in the bin, NONE when there is none for it, else what went wrong. In both of these it is still there.
static func put(path: String) -> String:
	if OS.get_name() != "Windows" or (Content.trash_to != "" and not none):
		return Content.trash(path)
	rescue(path)
	# Another launcher may be looking through the same folder. Each has a name of its own for its copy, and has it open until it
	# is done: Windows lets nobody delete or rename an open file, and closes it when a program dies.
	var by := path + STANDS_BY + str(OS.get_process_id())
	if not Paths.copy_file(path, by):
		return "There is no room for the copy that is kept until it is in the recycle bin."
	var held := FileAccess.open(by, FileAccess.READ)
	if held == null or held.get_length() != FileAccess.get_size(path):
		return "The copy that is kept until it is in the recycle bin couldn't be read."
	if between.is_valid():
		between.call()
	var before := _notes_of(path)
	var why := ""
	if none:
		DirAccess.remove_absolute(path)
	else:
		why = Content.trash(path)
	if between.is_valid():
		between.call()
	if FileAccess.file_exists(path):
		held.close()
		DirAccess.remove_absolute(by)
		return why if why != "" else "%s can't be moved to the recycle bin." % path
	if not none:
		for note: String in _notes_of(path):
			if not before.has(note):
				held.close()
				DirAccess.remove_absolute(by)
				return ""
	held.close()
	# (another launcher can have been quicker now that it is closed)
	return NONE if Paths.give_name(by, path) or FileAccess.file_exists(path) else "%s is called %s now." % [path, by.get_file()]


## The file that a copy which stands by is of, "" for any other name.
static func of(file: String) -> String:
	var at := file.rfind(STANDS_BY)
	return file.left(at) if at > 0 and file.substr(at + STANDS_BY.length()).is_valid_int() else ""


## What a put() that was cut off left of `path`: the file gets its name back; whether it did. When the file is there the copy goes.
## One that a running launcher still needs is open there, and neither can be done to it.
static func rescue(path: String) -> bool:
	var back := false
	for file in DirAccess.get_files_at(path.get_base_dir()):
		if of(file) != path.get_file():
			continue
		var by := path.get_base_dir().path_join(file)
		if not FileAccess.file_exists(path):
			back = Paths.give_name(by, path, 1) or back  # (a list of backups waits for nothing)
		elif FileAccess.get_size(by) <= FileAccess.get_size(path):  # (less: it was cut short)
			DirAccess.remove_absolute(by)
	return back


## The bin's notes ("$I..." beside each "$R...", the file itself) that name this path and still have their file.
static func _notes_of(path: String) -> Dictionary:
	var out := {}
	for full: String in {path: true, Installs.real_path(path.get_base_dir()).path_join(path.get_file()): true}:
		var drive := full.replace("\\", "/").left(3)
		if not drive.ends_with(":/"):
			continue  # on a network there is none
		var bin := drive + "$Recycle.Bin"
		var owners := DirAccess.open(bin) if DirAccess.dir_exists_absolute(bin) else null
		if owners == null:
			continue
		owners.include_hidden = true
		for owner in owners.get_directories():
			var dir := DirAccess.open(bin.path_join(owner))  # not another user's
			if dir == null:
				continue
			dir.include_hidden = true
			for file in dir.get_files().slice(0, MOST_NOTES):
				if file.begins_with("$I") and file.get_extension().to_lower() == path.get_extension().to_lower() \
						and dir.file_exists("$R" + file.substr(2)) and _names(bin.path_join(owner).path_join(file), full):
					out[owner + "/" + file] = true
	return out


static func _names(note: String, path: String) -> bool:
	var f := FileAccess.open(note, FileAccess.READ)
	if f == null or f.get_length() > 70000 or f.get_length() < 26:
		return false
	var bytes := f.get_buffer(f.get_length())
	var from := HEAD if bytes.decode_u64(0) == 2 else HEAD - 4
	return bytes.slice(from).get_string_from_utf16().replace("\\", "/").to_lower() == path.replace("\\", "/").to_lower()
