extends RefCounted
## The launcher's own settings (user://launcher.cfg), apart from Zenith's.

const Paths := preload("res://scripts/core/paths.gd")

const DEFAULTS := {
	"network": {
		"mode": "ask",  # ask (first start), auto (checks when it opens), manual (only when a button is pressed)
		"catalog_url": "",  # "" the built-in address (catalog.gd DEFAULT_URL)
	},
	"library": {
		"dir": "",  # "" Paths.default_library_dir()
		"added": [],  # folders of Zenith versions the player pointed at
		"off": [],  # those in the library that the player took off the list
		"current": "",  # the version Play starts: its folder
	},
	"game": {
		"extra_args": "",  # added after `--` at every start
		"keep_open": true,  # the launcher stays open while Zenith runs
	},
	"worlds": {
		"keep_backups": 0,  # of each save, the newest; 0 all (saves.gd over_limit)
		"folders": [],  # more folders with saves, which are only read (saves.gd add_folder)
	},
	"look": {
		"reduce_motion": "auto",  # auto (as the system says), on, off
		"text_size": 100,  # percent, one of ui/text_size.gd STEPS
	},
	"versions": {
		"noticed": "",  # the newest Zenith the player set aside or saw under Versions (releases.gd unnoticed)
	},
	"packs": {
		"looked": false,  # whether the player has opened the Mods tab, or said Not now (catalog.gd mods_to_see)
		"seen": [],  # the ids of the models for Factorio's mods the player was shown (catalog.gd new_mods)
	},
	"dlss": {"told": false, "before": ""},  # the hint after an install, once (dlss.gd tip); the upscaler before DLSS was turned on
	"news": {
		"seen": "",
		"sound": false,  # whether a video starts with sound: as it was in the last one (video_player.gd)
	},
	"window": {"place": Rect2i(), "maximized": false},  # as it was closed: ui/window_place.gd
}

signal changed(section: String, key: String)
signal not_saved  # once, until it can be saved again

var _cfg := ConfigFile.new()
var _file := ""
var _saved := true


func _init(file := "") -> void:
	_file = file if file != "" else Paths.config_file()
	Paths.rescue(_file)
	Paths.take_kept(_file)
	if FileAccess.file_exists(_file) and _cfg.load(_file) != OK:
		_cfg.clear()  # the next change writes a new one


func get_value(section: String, key: String) -> Variant:
	if _cfg.has_section_key(section, key):
		return _cfg.get_value(section, key)
	return DEFAULTS.get(section, {}).get(key)  # ConfigFile calls a null default an error


func set_value(section: String, key: String, value: Variant) -> void:
	_cfg.set_value(section, key, value)
	var before := _saved
	_saved = Paths.write_file(_file, _cfg.encode_to_text().to_utf8_buffer(), ".new", true)
	if before and not _saved:
		not_saved.emit()
	changed.emit(section, key)


func library_dir() -> String:
	var dir := str(get_value("library", "dir"))
	return dir if dir != "" else Paths.default_library_dir()
