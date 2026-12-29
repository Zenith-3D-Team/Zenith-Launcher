extends SceneTree
## A full disk: whatever the launcher writes, what the player had is still there afterwards, and nobody is told that it went
## well. Godot answers OK for a small file of which nothing has arrived, so the disk here (Paths.disk) cuts each file off
## after Godot has written it.
##   -s res://tests/disk_test.gd -- --scratch=<dir> --zenith-user-dir=<dir>/zenith --config=<dir>/launcher.cfg

const Args := preload("res://scripts/core/args.gd")
const Paths := preload("res://scripts/core/paths.gd")
const Config := preload("res://scripts/core/config.gd")
const Content := preload("res://scripts/core/content.gd")
const Settings := preload("res://scripts/core/zenith_settings.gd")
const Releases := preload("res://scripts/core/releases.gd")
const Report := preload("res://scripts/core/bug_report.gd")

## Its words as they are: taking out what is private needs the whole launcher.
class PlainReport extends Report:
	func text_of(file: Dictionary) -> Variant:
		return str(file["text"])


const HERS := "[graphics]\n\nview_radius=9\n\n[sound]\n\nmaster=0.4\n"

var _passed := 0
var _failed := 0
var _dir := ""
var _hit: Array[String] = []  # what the disk had no room for


func _initialize() -> void:
	_dir = Args.value("--scratch=").replace("\\", "/")
	for path: String in [Paths.zenith_user_dir(), Paths.config_file()]:
		if _dir == "" or not path.begins_with(_dir):
			print("FAIL  give --scratch, and the other folders inside it: ", path)
			quit(1)
			return
	_run()


func _check(ok: bool, what: String, more: Variant = "") -> void:
	print("ok    " if ok else "FAIL  ", what, "" if ok else "  %s" % more)
	_passed += int(ok)
	_failed += int(not ok)


func _write(path: String, text: String) -> String:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()
	return path


## Every file with this in its name keeps only `share` of itself.
func _full(share := 0.0, only := "") -> void:
	_hit.clear()
	Paths.disk = func(path: String) -> void:
		if only != "" and not path.contains(only):
			return
		_hit.append(path.get_file())
		var bytes := FileAccess.get_file_as_bytes(path)
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_buffer(bytes.slice(0, int(bytes.size() * share)))
		f.close()


func _room() -> void:
	Paths.disk = Callable()


func _run() -> void:
	_files()
	_zeniths_settings()
	await _own_settings()
	_power_cuts()
	_bigger_things()
	_report()
	_room()
	print("%d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _files() -> void:
	var file := _dir.path_join("a/one.txt")
	_check(Paths.write_file(file, "first".to_utf8_buffer()) and FileAccess.get_file_as_string(file) == "first", "with room a file is written")
	_check(Paths.write_file(file, "second".to_utf8_buffer()) and FileAccess.get_file_as_string(file) == "second" and DirAccess.get_files_at(file.get_base_dir()).size() == 1, "and written again, with nothing left beside it", DirAccess.get_files_at(file.get_base_dir()))
	_check(Paths.write_file(file, PackedByteArray()) and FileAccess.get_size(file) == 0, "an empty one too, when that is what it should be")
	Paths.write_file(file, "second".to_utf8_buffer())
	for c: Array in [[0.0, ""], [0.5, ""], [0.0, ".new"], [0.0, Paths.SPARE], [0.9, Paths.SPARE]]:
		_full(c[0], c[1])
		_check(not Paths.write_file(file, "third, and longer".to_utf8_buffer()) and not _hit.is_empty() and FileAccess.get_file_as_string(file) == "second" and DirAccess.get_files_at(file.get_base_dir()).size() == 1,
			"%d%% of %s arrives: it says no, and the old one stays whole" % [int(c[0] * 100), "all" if c[1] == "" else c[1]], [_hit, FileAccess.get_file_as_string(file), DirAccess.get_files_at(file.get_base_dir())])
	var to := _dir.path_join("a/two.txt")
	_full(0.5)
	_check(not Paths.copy_file(file, to) and not FileAccess.file_exists(to) and FileAccess.get_file_as_string(file) == "second", "half a copy is none")
	_room()
	_check(Paths.copy_file(file, to) and FileAccess.get_file_as_string(to) == "second", "with room it is one")


func _zeniths_settings() -> void:
	var file := Paths.zenith_user_dir().path_join("settings.cfg")
	_write(file, HERS)
	var zenith: Object = Settings.new()
	for share: float in [0.0, 0.3]:
		_full(share)
		_check(not bool(zenith.call("set_value", "graphics", "view_radius", 12)) and FileAccess.get_file_as_string(file) == HERS, "Zenith's settings stay as they were (%d%% arrives)" % int(share * 100), FileAccess.get_file_as_string(file))
		_check(int(zenith.call("get_value", "graphics", "view_radius")) == 9, "and the launcher shows what is in them", zenith.call("get_value", "graphics", "view_radius"))
	_room()
	_check(bool(zenith.call("set_value", "graphics", "view_radius", 12)), "with room again it is saved")
	var read := ConfigFile.new()
	_check(read.load(file) == OK and read.get_value("graphics", "view_radius") == 12 and read.get_value("sound", "master") == 0.4, "with all that was in them", FileAccess.get_file_as_string(file))


func _own_settings() -> void:
	var config: Object = Config.new()
	config.call("set_value", "library", "dir", "D:/Zenith")
	var kept := FileAccess.get_file_as_string(Paths.config_file())
	var told := [0]
	config.connect("not_saved", func() -> void: told[0] += 1)
	_full()
	for i in 3:
		config.call("set_value", "look", "reduce_motion", "on" if i % 2 == 0 else "off")
	_check(FileAccess.get_file_as_string(Paths.config_file()) == kept and kept.contains("D:/Zenith"), "the launcher's own settings stay as they were", FileAccess.get_file_as_string(Paths.config_file()))
	_check(told[0] == 1 and str(config.call("get_value", "look", "reduce_motion")) == "on", "it says so once, and goes by the new ones while it is open", told)
	_room()
	config.call("set_value", "look", "reduce_motion", "off")
	_check(str((Config.new() as Object).call("get_value", "look", "reduce_motion")) == "off" and str((Config.new() as Object).call("get_value", "library", "dir")) == "D:/Zenith", "with room again both are saved")
	_full()
	config.call("set_value", "look", "reduce_motion", "on")
	_check(told[0] == 2, "and the next full disk is told of again", told)
	_room()
	await process_frame


## The next start of the launcher after a power cut took what `file` had: nothing in it, or as many zeros.
func _cut(file: String, zeros := false) -> void:
	var size := FileAccess.get_size(file) if zeros else 0
	var bytes := PackedByteArray()
	bytes.resize(size)
	var f := FileAccess.open(file, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()


func _power_cuts() -> void:
	const KEPT := ".launcher-kept"
	_room()
	for zeros: bool in [false, true]:
		var how := "zeros" if zeros else "nothing"
		# The launcher's own.
		var file := Paths.config_file()
		_write(file, "[library]\n\ndir=\"D:/Zenith\"\n")
		var config: Object = Config.new()
		for i in 3:
			config.call("set_value", "look", "reduce_motion", "on" if i % 2 == 0 else "off")
		_cut(file, zeros)
		config = Config.new()
		_check(str(config.call("get_value", "library", "dir")) == "D:/Zenith" and str(config.call("get_value", "look", "reduce_motion")) == "auto", "a power cut leaves %s of the launcher's settings: those of its last start are used" % how, FileAccess.get_file_as_string(file))
		config = Config.new()
		_check(not FileAccess.file_exists(file + KEPT) and str(config.call("get_value", "library", "dir")) == "D:/Zenith", "and the copy goes at the next start that finds them good")
		# Zenith's.
		file = Paths.zenith_user_dir().path_join("settings.cfg")
		_write(file, HERS)
		var zenith: Object = Settings.new()
		for v: int in [12, 13]:
			zenith.call("set_value", "graphics", "view_radius", v)
		_cut(file, zeros)
		zenith = Settings.new()
		_check(FileAccess.get_file_as_string(file) == HERS and int(zenith.call("get_value", "graphics", "view_radius")) == 9, "Zenith's settings with %s in them: as they were before the launcher changed them" % how, FileAccess.get_file_as_string(file))
		# Zenith wrote them in between: that is what the copy has to be of.
		zenith.call("set_value", "graphics", "view_radius", 14)
		_write(file, HERS.replace("9", "20"))
		OS.execute(Args.value("--python="), ["-c", "import os,sys,time; os.utime(sys.argv[1],(time.time()-100,)*2)", file])
		zenith.call("set_value", "graphics", "view_radius", 15)
		_cut(file, zeros)
		zenith = Settings.new()
		_check(int(zenith.call("get_value", "graphics", "view_radius")) == 20, "with what Zenith wrote since", FileAccess.get_file_as_string(file))
		# Zenith's own spare copy is newer than the launcher's: that one is Zenith's to use.
		zenith.call("set_value", "graphics", "view_radius", 16)
		_write(file + ".zenith-spare", HERS)
		_cut(file, zeros)
		zenith = Settings.new()
		_check(FileAccess.get_file_as_string(file) != HERS and not FileAccess.get_file_as_string(file).contains("view_radius") and not bool(zenith.call("set_value", "sound", "master", 0.1)), "a newer spare copy of Zenith's is left to Zenith", FileAccess.get_file_as_string(file))
		DirAccess.remove_absolute(file + ".zenith-spare")
		DirAccess.remove_absolute(file + KEPT)
		DirAccess.remove_absolute(file)
	# The player deletes the settings to start afresh.
	var mine := _write(Paths.zenith_user_dir().path_join("settings.cfg"), HERS)
	(Settings.new() as Object).call("set_value", "graphics", "view_radius", 12)
	DirAccess.remove_absolute(mine)
	Settings.new()
	_check(not FileAccess.file_exists(mine), "settings the player deleted don't come back")


func _zip(path: String, files: Dictionary) -> String:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var zip := ZIPPacker.new()
	zip.open(path)
	for name: String in files:
		zip.start_file(name)
		zip.write_file(str(files[name]).to_utf8_buffer())
		zip.close_file()
	zip.close()
	return path


func _bigger_things() -> void:
	var was := _dir.path_join("versions/old")
	_write(was.path_join("models/Mine.zip"), "my pack")
	_write(was.path_join("addons/loose/addon.json"), "{}")
	for only: String in ["Mine.zip", "addon.json"]:
		_full(0.5, only)
		var to := _dir.path_join("versions/new-" + only.get_basename())
		_check(Releases.carry_over(was, to).contains("disk has room") and FileAccess.get_file_as_string(was.path_join("models/Mine.zip")) == "my pack", "%s cut off on its way to a new version is told of" % only, Releases.carry_over(was, to))
	_room()
	_check(Releases.carry_over(was, _dir.path_join("versions/new")) == "" and FileAccess.get_file_as_string(_dir.path_join("versions/new/models/Mine.zip")) == "my pack", "with room they come along")
	var zip := _zip(_dir.path_join("z/zenith.zip"), {"Zenith/BUILD.json": "{\"version\": 1}", "Zenith/data/a.bin": "a".repeat(5000)})
	_full(0.5, "a.bin")
	_check(Releases.unpack_here(zip, _dir.path_join("z/one")).contains("disk has room"), "a download that isn't unpacked whole is told of")
	_room()
	_check(Releases.unpack_here(zip, _dir.path_join("z/two")) == "" and Releases.is_whole(zip, _dir.path_join("z/two")), "one that is, isn't")
	_write(_dir.path_join("z/two/Zenith/data/a.bin"), "a")
	_check(not Releases.is_whole(zip, _dir.path_join("z/two")), "a file cut off by another unpacker is found")
	DirAccess.remove_absolute(_dir.path_join("z/two/Zenith/data/a.bin"))
	_check(not Releases.is_whole(zip, _dir.path_join("z/two")), "and one that is missing")


func _report() -> void:
	var report := PlainReport.new()
	var file := _dir.path_join("r/report.zip")
	DirAccess.make_dir_recursive_absolute(file.get_base_dir())
	var take: Array = [{"name": "report.txt", "path": "", "text": "It broke. ".repeat(400)}, {"name": "zenith/b.txt", "path": "", "text": "more"}, {"name": "gone.txt", "path": "", "text": ""}]
	_check(bool(report.call("_write", file, take)), "a report is written")
	_full(0.7)
	_check(not bool(report.call("_write", file, take)), "one cut off isn't called written")
	_room()
