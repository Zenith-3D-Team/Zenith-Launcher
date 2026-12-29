extends RefCounted
## Where Zenith and the launcher keep their files. Zenith's user folder is found beside the launcher's own (both are
## Godot programs: <data>/Godot/app_userdata/<name>). Everything the launcher changes of Zenith's is in there or in an
## installed version's folder; nothing in Factorio's folders is ever written.

const Args := preload("res://scripts/core/args.gd")

const COMPARED := 4 * 1024 * 1024  # bytes: a copy of a larger file is known by its size alone
const SPARE := ".launcher-spare"  # replace_file()'s copy of the old file, there only while it works
const KEPT := ".launcher-kept"  # a settings file as the last start found it, there from the first change until the next start
const UPDATE := "Zenith-Launcher-update"  # beside the launcher's program: an update of the launcher itself (self_update.gd STAGE)
const NOTHING := "; nothing kept\n"  # a settings file with nothing in it: never an empty one, which is what a power cut leaves


static func _norm(path: String) -> String:
	return path.strip_edges().replace("\\", "/").simplify_path()


## settings.cfg, saves/, addons/, server-data/, logs/ (client/scripts/menu/paths.gd and settings.gd).
static func zenith_user_dir() -> String:
	var given := Args.value("--zenith-user-dir=")
	if given != "":
		return _norm(given)
	return _norm(OS.get_user_data_dir().get_base_dir().path_join("Zenith"))


static func zenith_settings_file() -> String:
	return zenith_user_dir().path_join("settings.cfg")


## The add-ons the player added; Zenith reads .zip files here as they are.
static func user_addons_dir() -> String:
	return zenith_user_dir().path_join("addons")


## The player's Pictures folder, "" when the system has none. With another user folder for Zenith and none given for this one
## there is none either, so that no test ever comes near the player's own pictures.
static func pictures_dir() -> String:
	var given := Args.value("--pictures-dir=")
	if given != "" or Args.value("--zenith-user-dir=") != "":
		return _norm(given)
	return _norm(OS.get_system_dir(OS.SYSTEM_DIR_PICTURES))


static func zenith_logs_dir() -> String:
	return zenith_user_dir().path_join("logs")


static func cache_dir() -> String:
	var given := Args.value("--cache-dir=")
	return _norm(given) if given != "" else ProjectSettings.globalize_path("user://cache")


static func config_file() -> String:
	var given := Args.value("--config=")
	return _norm(given) if given != "" else ProjectSettings.globalize_path("user://launcher.cfg")


## Where versions are installed unless the player picked a folder: local, not roaming, since a version is over 1 GB.
static func default_library_dir() -> String:
	var given := Args.value("--library-dir=")
	if given != "":
		return _norm(given)
	var local := OS.get_environment("LOCALAPPDATA") if OS.get_name() == "Windows" else OS.get_data_dir()
	return _norm(local.path_join("Zenith/versions"))


## This system's name in the release files (tools/release/package.py): Zenith-<version>-<platform>.zip.
static func platform() -> String:
	var arm := Engine.get_architecture_name().begins_with("arm")
	match OS.get_name():
		"Windows":
			return "windows-arm64-unsupported" if arm else "windows"
		"macOS":
			return "macos-unsupported"
	return "linux-arm64-unsupported" if arm else "linux"


## Tests: what a disk does to a file that Godot has just written there, called with its path.
static var disk := Callable()


## Writes a small file whole, or leaves the one that is there as it is. True only when it has been read back: Godot writes
## the last of a file as it closes it, all of a small one, and when the disk is full then it still says that all went well.
##
## A power cut is another matter. Godot can only hand the bytes to the system (flush(); it has no fsync), and the system may
## write the new name to the disk before what is in the file: then the file can be there and be empty. A crash of the launcher
## alone does no such thing. `keep`, for a settings file: the good one that was there stays beside it as KEPT (take_kept()).
##
## `quickly`, for a file that Zenith reads too: it is missing for as short as can be, and not between two steps of the launcher's.
static func write_file(target: String, bytes: PackedByteArray, beside := ".new", keep := false, quickly := false) -> bool:
	DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	var made := target + beside
	var f := FileAccess.open(made, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(bytes)
	f.flush()
	f.close()
	if disk.is_valid():
		disk.call(made)
	if FileAccess.get_file_as_bytes(made) != bytes:
		DirAccess.remove_absolute(made)
		return false
	return replace_file(made, target, keep, quickly)


## Copies a file; true only when all of it has arrived, for the same reason. What came of a copy that didn't is gone.
static func copy_file(from: String, to: String) -> bool:
	var ok := DirAccess.copy_absolute(from, to) == OK
	if ok and disk.is_valid():
		disk.call(to)
	ok = ok and FileAccess.get_size(to) == FileAccess.get_size(from) \
			and (FileAccess.get_size(from) > COMPARED or FileAccess.get_file_as_bytes(to) == FileAccess.get_file_as_bytes(from))
	if not ok and FileAccess.file_exists(to):
		DirAccess.remove_absolute(to)
	return ok


## Puts the finished file `made` in the place of `target`; false when it couldn't, with `target` as it was and `made`
## gone. On Windows Godot deletes `target` before it moves the new one, so a copy stands by until that went well.
static func replace_file(made: String, target: String, keep := false, quickly := false) -> bool:
	var spare := target + SPARE
	if FileAccess.file_exists(target) and not copy_file(target, spare):
		DirAccess.remove_absolute(made)
		return false
	if keep and not FileAccess.file_exists(target + KEPT) and good_cfg(target):
		DirAccess.rename_absolute(target, target + KEPT)  # moved: what was written long ago is on the disk, a copy may not be
	var ok := quickly and system_moves(made, target, true)
	if quickly and not ok:
		print(GODOTS)
	ok = ok or DirAccess.rename_absolute(made, target) == OK
	if not ok:
		rescue(target)
		if FileAccess.file_exists(made):
			DirAccess.remove_absolute(made)
	if FileAccess.file_exists(spare) and FileAccess.file_exists(target):
		DirAccess.remove_absolute(spare)
	return ok


## Gives a file another name in its folder, never one that a file or a folder has by then; true when it has it. For a world or a backup:
## Godot's own rename on Windows deletes the file that has the name, and the one of Linux writes over it. A look just before leaves a
## moment for another program, so the system's own command does it, which refuses. Only where that can't do it at all, and not because the
## file is in use, is it the look alone, once, and never for a name that differs in its letters' case alone: Godot does that in two steps.
## Windows gives an open file no new name, and the launcher's own threads read saves too. They are done in a moment, so it is tried `tries`
## times, for about a second.
static func give_name(from: String, to: String, tries := 10) -> bool:
	if not FileAccess.file_exists(from) or is_taken(from, to):
		return false
	var cannot := _no_command_for(from, to)
	for i in 1 if cannot else tries:
		if i > 0:
			OS.delay_msec(80)
		if system_moves(from, to):
			return true
		if not FileAccess.file_exists(from) or is_taken(from, to):
			return false
	if not cannot or is_there(to):
		return false
	if before_godots.is_valid():
		before_godots.call()
	print(GODOTS)
	return DirAccess.rename_absolute(from, to) == OK


static var before_godots := Callable()  # tests: the moment before Godot's own rename


## Whether the system's command isn't there, or is the one of Windows, which knows no path of more than some 250 letters.
static func _no_command_for(from: String, to: String) -> bool:
	if OS.get_name() != "Windows":
		return no_command or not ["/bin/mv", "/usr/bin/mv"].any(func(file: String) -> bool: return FileAccess.file_exists(file))
	return no_command or maxi(from.length(), to.length()) >= 248 or not FileAccess.file_exists(OS.get_environment("SystemRoot").path_join("System32/cmd.exe"))


const GODOTS := "files: the system's own command gave a file no new name, so Godot did"


## Whether something other than the file `from` has the name `to` in its folder. Two names can be one for place() and two for this disk.
static func is_taken(from: String, to: String) -> bool:
	if not is_there(to) or place(from) != place(to):
		return is_there(to)
	var dir := to.get_base_dir()
	return Array(DirAccess.get_files_at(dir) + DirAccess.get_directories_at(dir)).filter(func(name: String) -> bool: return place(name) == place(to.get_file())).size() > 1


## A text as an argument of OS.execute() on Linux and macOS, where Godot puts it between double quotes and hands the line to a shell: with
## these four characters escaped, names reach programs as they are (client/scripts/menu/programs.gd as_given). Not for Windows, nor for
## OS.create_process(), which has no shell between.
static func argument(text: String) -> String:
	return text.replace("\\", "\\\\").replace("\"", "\\\"").replace("$", "\\$").replace("`", "\\`")


static func is_there(path: String) -> bool:
	return FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path)


static var no_command := false  # tests: a computer where it can't be started
static var _one_at_a_time := Mutex.new()


## The half of give_name() that doesn't look first. `over`: a file that has the name is replaced, in as short a moment as Windows can.
static func system_moves(from: String, to: String, over := false) -> bool:
	if no_command or from.get_base_dir() != to.get_base_dir():
		return false
	if OS.get_name() != "Windows":
		OS.execute("mv", ["-f" if over else "-n", "--", argument(from), argument(to)])
		return not FileAccess.file_exists(from) and FileAccess.file_exists(to)
	var shell := OS.get_environment("SystemRoot").path_join("System32/cmd.exe")
	# Through the environment, because a name may have a % or a & in it.
	_one_at_a_time.lock()
	OS.set_environment("ZENITH_FROM", "\"%s\"" % from.replace("/", "\\"))
	OS.set_environment("ZENITH_TO", "\"%s\"" % (to.replace("/", "\\") if over else to.get_file()))
	var ok := FileAccess.file_exists(shell) and OS.execute(shell, ["/d", "/v:on", "/c", "%s !ZENITH_FROM! !ZENITH_TO!" % ("move /y" if over else "ren")]) == 0
	OS.unset_environment("ZENITH_FROM")
	OS.unset_environment("ZENITH_TO")
	_one_at_a_time.unlock()
	return ok and FileAccess.file_exists(to)


## A path to compare with another, or to keep a note under (client saves.gd norm). On Windows upper and lower case are the same file, but
## only letters that are each other's: "İ" and "i" are two, though the one's lower case is the other.
static func place(path: String) -> String:
	path = path.replace("\\", "/").simplify_path()
	if OS.get_name() != "Windows":
		return path
	var low := path.to_lower()
	for i in path.length():
		if path.unicode_at(i) > 127 and low[i] != path[i] and low[i].to_upper() != path[i]:
			low[i] = path[i]
	return low


## Brings `target` back from the copy when replace_file() was cut off before the new file was in place.
static func rescue(target: String) -> void:
	if FileAccess.file_exists(target + SPARE) and not FileAccess.file_exists(target):
		DirAccess.rename_absolute(target + SPARE, target)


## Whether a settings file is whole, as far as can be told (client/scripts/util/safe_file.gd good_cfg). Godot reads one that a
## full disk or a power cut emptied, or filled with zeros, without a word.
static func good_cfg(file: String) -> bool:
	var cfg := ConfigFile.new()
	return FileAccess.file_exists(file) and cfg.load(file) == OK \
			and (not cfg.get_sections().is_empty() or FileAccess.get_file_as_string(file).strip_edges().begins_with(";"))


## A settings file is there and isn't whole, or Zenith was stopped while it put a new one in its place. Zenith repairs both.
static func damaged_cfg(file: String) -> bool:
	return not good_cfg(file) if FileAccess.file_exists(file) else FileAccess.file_exists(file + ".zenith-old")


## At a start: a settings file that isn't whole is put right from KEPT, and what was in it stays as .damaged. Else KEPT has
## done its work.
static func take_kept(file: String) -> void:
	if FileAccess.file_exists(file) and not good_cfg(file):
		if FileAccess.get_size(file) > 0:
			copy_file(file, file + ".damaged")
		if good_cfg(file + KEPT):
			write_file(file, FileAccess.get_file_as_bytes(file + KEPT))
	elif FileAccess.file_exists(file + KEPT):
		DirAccess.remove_absolute(file + KEPT)


## The program inside a version's folder.
static func program_name() -> String:
	match OS.get_name():
		"Windows":
			return "Zenith.exe"
		"macOS":
			return "Zenith.app/Contents/MacOS/Zenith"
	return "Zenith.arm64" if Engine.get_architecture_name().begins_with("arm") else "Zenith.x86_64"
