extends RefCounted
## Reads and changes Zenith's own settings.cfg (client/scripts/menu/settings.gd) the way Zenith does: Godot's ConfigFile,
## only the keys that differ from the default are written, everything else in the file stays as it is.
##
## Two rules keep the player's file safe:
## - Zenith holds the whole file in memory and writes all of it, so a change made while it runs would be lost (or undo
##   its own). `locked` (game.gd sets it) refuses changes meanwhile.
## - A file that isn't there yet is made with Zenith's marks for a new one (FRESH_META). Without
##   `addons_off_by_default`, Zenith takes the file for an old one and switches on every add-on it finds
##   (addon_loader.gd _migrate_once); the others would undo a choice made here (settings.gd's _..._once functions).

const Paths := preload("res://scripts/core/paths.gd")

## [meta] of a settings file Zenith makes. tests/ compares it with client/scripts/menu/settings.gd.
const FRESH_META := ["addons_off_by_default", "ssao_off", "belt_auto", "mod_anim_off", "full_screen_resolution",
	"resolution_real", "grass_preset", "blades_preset", "dual_distance_migrated", "wind_volume", "server_first_off",
	"cliff_wall_off", "looks_left_download"]

## Zenith's user folder before it had its name (settings.gd copy_old_user_folder).
const OLD_NAME := "Factorio 3D"

## What to do when the file can't be changed. (0.3.3 has no spare copy.)
const DAMAGED := "Zenith's settings file is damaged or can't be written, so nothing was changed. Start Zenith 0.3.4 or newer once: it repairs the file from its spare copy. Then try again."
const NOT_SAVED := "The setting wasn't saved. Zenith may be running, or its settings file can't be read or written."

signal changed(section: String, key: String)

## Zenith is running: set_value and reset_value change nothing and return false.
var locked := false
var _file := ""
var _cfg := ConfigFile.new()
var _stamp := -1
var _ours := 0  # the file's time when this launcher last read it at its start or wrote it


func _init(file := "") -> void:
	_file = file if file != "" else Paths.zenith_settings_file()
	Paths.rescue(_file)
	# Zenith makes a spare copy of its own at each start. When that one is newer than ours, the repair is Zenith's.
	if Paths.good_cfg(_file) or _time(_file + Paths.KEPT) > _time(_file + ".zenith-spare"):
		Paths.take_kept(_file)
	reload()
	_ours = _time(_file)


static func _time(file: String) -> int:
	return FileAccess.get_modified_time(file) if FileAccess.file_exists(file) else 0


## Reads the file again when it changed on disk (Zenith wrote it). Pages call it when they are shown.
func reload() -> void:
	var stamp := FileAccess.get_modified_time(_file) if FileAccess.file_exists(_file) else 0
	if stamp == _stamp and stamp != 0:
		return
	_stamp = stamp
	_cfg = ConfigFile.new()
	_cfg.load(_file)


func exists() -> bool:
	return FileAccess.file_exists(_file)


func has_value(section: String, key: String) -> bool:
	return _cfg.has_section_key(section, key)


func get_value(section: String, key: String, fallback: Variant = null) -> Variant:
	return _cfg.get_value(section, key) if _cfg.has_section_key(section, key) else fallback


## False when nothing was changed: Zenith is running, or the file can't be read or written.
func set_value(section: String, key: String, value: Variant) -> bool:
	return set_values({"%s/%s" % [section, key]: value})


## Back to Zenith's default.
func reset_value(section: String, key: String) -> bool:
	return set_values({"%s/%s" % [section, key]: null})


## Several at once, "section/key" -> its value or null for Zenith's default: the file is written once, or not at all.
func set_values(values: Dictionary) -> bool:
	if not _open():
		return false
	var done: Array = []
	for id: String in values:
		var section := id.get_slice("/", 0)
		var key := id.substr(section.length() + 1)
		if values[id] != null:
			_cfg.set_value(section, key, values[id])
		elif _cfg.has_section_key(section, key):
			_cfg.erase_section_key(section, key)
		else:
			continue
		done.append([section, key])
	return done.is_empty() or _save(done)


## Why a change was refused, for the player: what to do when the file is damaged, else "".
func setting_problem() -> String:
	return DAMAGED if not locked and Paths.damaged_cfg(_file) else ""


## The words for a setting of `zenith` that wasn't saved.
static func not_saved(zenith: Object) -> String:
	var why := str(zenith.call("setting_problem")) if zenith.has_method("setting_problem") else ""
	return why if why != "" else NOT_SAVED


func _open() -> bool:
	if locked or Paths.damaged_cfg(_file):
		return false  # a damaged file is Zenith's to deal with: it would take what is written now for all there was
	var fresh := ConfigFile.new()
	if FileAccess.file_exists(_file):
		if fresh.load(_file) != OK:
			return false
	elif DirAccess.dir_exists_absolute(_file.get_base_dir().get_base_dir().path_join(OLD_NAME)):
		return false  # Zenith copies the player's files from there at its first start, but only while it has no settings
	else:
		for mark: String in FRESH_META:
			fresh.set_value("meta", mark, true)
	_cfg = fresh
	return true


func _save(done: Array) -> bool:
	# Beside it first, then in its place: a crash half way, or a full disk, leaves the player's file whole.
	if _time(_file) != _ours and FileAccess.file_exists(_file + Paths.KEPT):
		DirAccess.remove_absolute(_file + Paths.KEPT)  # Zenith has written the file since: what it wrote is kept instead
	var text := _cfg.encode_to_text()
	if not Paths.write_file(_file, (text if text.strip_edges() != "" else Paths.NOTHING).to_utf8_buffer(), ".launcher", true):
		_stamp = -1
		reload()  # what is in the file still holds
		return false
	_stamp = FileAccess.get_modified_time(_file)
	_ours = _stamp
	for d: Array in done:
		changed.emit(d[0], d[1])
	return true
