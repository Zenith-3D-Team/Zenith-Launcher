extends RefCounted
## Finds the player's Factorio the way Zenith does (client/scripts/menu/paths.gd): the [factorio] executable setting,
## else Steam's libraries, else the standalone folders. Only read, never written. On Linux it looks in more places than
## Zenith, so game.gd tells Zenith which one it found.
##
## It is asked before the first frame (the typeface), so the answer is remembered until the setting changes or
## search_again() is called. While something is wrong with it, look_again() is called when the launcher's window gets the
## focus: the player may have come back from installing or updating Factorio.

const Installs := preload("res://scripts/core/installs.gd")
const ZenithSettings := preload("res://scripts/core/zenith_settings.gd")
const PICKER := "res://scripts/ui/picker.gd"

const EXE := "bin/x64/factorio.exe"
const OLDEST := "2.1"
## Where the program may be under a folder somebody picked: the install, its bin folder, or the .app.
const UNDER := [EXE, "x64/factorio.exe", "factorio.exe", "bin/x64/factorio", "x64/factorio", "factorio", "Contents/MacOS/factorio",
	"factorio.app/Contents/MacOS/factorio"]
## Where Steam has its folder on Linux and macOS, under the home folder: the usual places, Flatpak's and Snap's.
const STEAMS := [".steam/steam", ".steam/root", ".local/share/Steam", ".var/app/com.valvesoftware.Steam/.local/share/Steam",
	".var/app/com.valvesoftware.Steam/data/Steam", "snap/steam/common/.local/share/Steam", "Library/Application Support/Steam"]
## A Steam from Flatpak or Snap gives its games a home folder of their own, with Factorio's saves in it.
const SANDBOXES := [".var/app/com.valvesoftware.Steam", "snap/steam/common"]
## Where a Factorio that isn't Steam's may be on Linux: the download from factorio.com unpacked, and GOG's installer.
const ALONE := ["factorio", "Factorio", "Games/factorio", "Games/Factorio", "Downloads/factorio", "GOG Games/Factorio/game"]
const WINDOWS_ONE := "This is Factorio for Windows, which Steam runs through Proton. Zenith needs the one for Linux: in Steam, open Factorio's Properties, Compatibility, and switch off the forced compatibility tool."
## Factorio's "section/key" in config.ini -> Zenith's (client/scripts/menu/factorio_settings.gd MAP), for the settings
## the launcher shows.
const GAME_SETTINGS := {
	"sound/master-volume": "sound/master",
	"sound/game-effects-volume": "sound/effects",
	"sound/music-volume": "sound/music",
	"sound/gui-effects-volume": "sound/ui",
	"sound/environment-sounds-volume": "sound/environment",
	"sound/weapons-volume": "sound/weapons",
	"sound/alerts-volume": "sound/alerts",
	"graphics/v-sync": "graphics/vsync",
	"graphics/show-clouds": "graphics/clouds",
	"graphics/show-decoratives": "graphics/decoratives",
	"interface/smart-belt-building": "interface/smart_belt_building",
	"interface/zoom-towards-cursor": "interface/zoom_to_cursor",
	"other/autosave-interval": "factorio/autosave_interval",
}
const UI_SCALES := ["0.75", "1.0", "1.25", "1.5", "1.75", "2.0"]
const COLOR_FILTERS := ["protanopia", "deuteranopia", "tritanopia", "protanopia-correction",
	"deuteranopia-correction", "tritanopia-correction"]

const SERVER_ONE := "This is Factorio's server download (headless), without pictures and sounds. Zenith needs the full game: install Factorio from Steam, or download it from factorio.com with your account, and choose that one."

const LOOK_EVERY := 4000  # msec, when the window gets the focus

signal changed

var app: Object
var _looking := false
var _looked_at := -LOOK_EVERY
var _exe := ""
var _version := ""
var _windows_one := false  # there is none for this system, but the one for Windows (Proton)
var _searched := false
var _game_settings := {}
var _game_settings_stamp := ""


func setup(a: Object) -> void:
	app = a
	var zenith: Object = app.get("zenith")
	if zenith != null:
		zenith.connect("changed", _on_setting)
	(Engine.get_main_loop() as SceneTree).root.focus_entered.connect(_on_window_focus)


func _on_setting(section: String, key: String) -> void:
	if section == "factorio" and key == "executable":
		search_again()


func search_again() -> void:
	_searched = false
	changed.emit()


func _on_window_focus() -> void:
	if _searched and Time.get_ticks_msec() - _looked_at >= LOOK_EVERY and problem() != "":
		look_again()


## Looks for Factorio again without holding the window up (asking Windows' registry takes a while); `changed` only when
## the answer is another one. Awaited: what is still wrong, or "".
func look_again() -> String:
	while _looking:
		await (Engine.get_main_loop() as SceneTree).process_frame
	_looking = true
	_looked_at = Time.get_ticks_msec()
	var zenith: Object = app.get("zenith") if app != null else null
	if zenith != null:
		zenith.call("reload")  # it may have been chosen in Zenith
	var before := [exe(), version(), _windows_one]
	var said := _configured()
	var found: Array = await Installs.on_worker(_answer_for.bind(said))
	_looking = false
	if said == _configured() and found != before:
		_take(found)
		_searched = true
		changed.emit()
	return problem()


## The system's window for choosing Factorio's program; the choice goes into Zenith's settings. `from` is any control in
## the window.
func choose(from: Control) -> void:
	var filters := PackedStringArray(["factorio.exe;Factorio"]) if OS.get_name() == "Windows" else PackedStringArray(["factorio;Factorio"])
	(load(PICKER) as GDScript).call("pick", from, "Choose Factorio's program", exe().get_base_dir(), _on_chosen, filters)


func _on_chosen(path: String) -> void:
	var why := use(path)
	if app.has_method("toast"):
		app.call("toast", why if why != "" else "Factorio %s is used from now on." % version() if version() != "" else "This Factorio is used from now on.", "bad" if why != "" else "good")


## Makes Zenith use the Factorio at `path` (its program or its folder). "" or what is wrong; one that isn't Factorio isn't
## taken.
func use(path: String) -> String:
	path = path.replace("\\", "/")
	if _in_folder(path) == "":
		if _is_for_windows(path):
			return WINDOWS_ONE
		return "Factorio isn't in %s. Choose its program, %s." % [path, EXE.get_file() if OS.get_name() == "Windows" else "factorio"]
	if is_server_only(data_of(_in_folder(path))):
		return SERVER_ONE
	if not bool((app.get("zenith") as Object).call("set_value", "factorio", "executable", path)):
		return ZenithSettings.not_saved(app.get("zenith"))
	return problem()


## factorio.exe, or "" when there is none. A path set in Zenith that isn't there is answered as "".
func exe() -> String:
	_search()
	return _exe


## "2.1.24", or "".
func version() -> String:
	_search()
	return _version


## The install's data folder, or "".
func data_dir() -> String:
	var program := exe()
	return data_of(program) if program != "" else ""


func fonts_dir() -> String:
	var data := data_dir()
	return data.path_join("core/fonts") if data != "" else ""


## Factorio's own saves, or "" when there are none. Only read (saves.gd copies out of it).
func saves_dir() -> String:
	for dir in write_dirs():
		if DirAccess.dir_exists_absolute(dir.path_join("saves")):
			return dir.path_join("saves")
	return ""


## Why Zenith can't play with this Factorio, or "".
func problem() -> String:
	if exe() == "":
		if _windows_one:
			return WINDOWS_ONE
		var said := _configured()
		if said != "":
			return "Factorio isn't at %s, where Zenith's settings say it is." % said
		return "Factorio wasn't found on this computer. Zenith needs Factorio %s or newer; if you have it, choose its program." % OLDEST
	if version() != "" and is_older(version(), OLDEST):
		return "This computer has Factorio %s, and Zenith needs %s or newer. Update Factorio, then start Zenith." % [version(), OLDEST]
	if is_server_only(data_dir()):
		return SERVER_ONE
	return ""


## Whether `data` is of the download for servers, which has the game's rules but none of its pictures. Since 2.1.28 it has the
## folders "graphics" too, with only shaders and descriptions of the pictures in them.
static func is_server_only(data: String) -> bool:
	return FileAccess.file_exists(data.path_join("base/info.json")) and not DirAccess.dir_exists_absolute(data.path_join("core/graphics/icons")) \
			and not DirAccess.dir_exists_absolute(data.path_join("base/graphics/icons"))


static func is_older(a: String, b: String) -> bool:
	var x := a.split(".")
	var y := b.split(".")
	for i in y.size():
		var p := int(x[i]) if i < x.size() else 0
		if p != int(y[i]):
			return p < int(y[i])
	return false


static func data_of(program: String) -> String:
	var bin := program.get_base_dir()
	if bin.ends_with("Contents/MacOS"):
		return bin.path_join("../data").simplify_path()
	return bin.path_join("../../data").simplify_path()


## Tests only: ZENITH_NO_FACTORIO=1 finds none (as in Zenith).
static func _none() -> bool:
	return OS.get_environment("ZENITH_NO_FACTORIO") == "1"


func _configured() -> String:
	var zenith: Object = app.get("zenith") if app != null else null
	var said: Variant = zenith.call("get_value", "factorio", "executable", "") if zenith != null else ""
	return str(said).strip_edges().replace("\\", "/")


func _search() -> void:
	if _searched:
		return
	_searched = true
	_take(_answer_for(_configured()))


func _take(found: Array) -> void:
	_exe = str(found[0])
	_version = str(found[1])
	_windows_one = bool(found[2])


## [the program, its version, whether only the one for Windows is there] for what Zenith's setting says. Also on a worker
## thread.
static func _answer_for(said: String, system := OS.get_name()) -> Array:
	var program := _in_folder(said, system) if said != "" else "" if _none() else _find(_steam_folders(system), system)
	if program == "":
		return ["", "", _is_for_windows(said, system)]
	var info := data_of(program).path_join("base/info.json")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(info)) if FileAccess.file_exists(info) else null
	return [program, str((parsed as Dictionary).get("version", "")) if parsed is Dictionary else "", false]


## Elsewhere than on Windows: whether there is a Factorio for Windows at `said`, or in Steam's folders for "".
static func _is_for_windows(said: String, system := OS.get_name()) -> bool:
	if system == "Windows" or (said == "" and _none()):
		return false
	return _in_folder(said, "") != "" if said != "" else _steam_folders(system).any(func(steam: String) -> bool: return _in_steam(steam, "") != "")


## What can be the program on `system`: Steam puts factorio.exe on Linux too, when it is told to use Proton. "": any.
static func _names(all: Array, system: String) -> Array:
	return all if system in ["Windows", ""] else all.filter(func(name: String) -> bool: return not name.ends_with(".exe"))


static func _in_folder(path: String, system := OS.get_name()) -> String:
	if _is_program(path, system):
		return path
	for sub: String in _names(UNDER, system):
		if _is_program(path.path_join(sub), system):
			return path.path_join(sub)
	return ""


## Whether `path` is Factorio's program with its data where it belongs, and not some other file.
static func _is_program(path: String, system := OS.get_name()) -> bool:
	return _names(["factorio", "factorio.exe"], system).has(path.get_file().to_lower()) and FileAccess.file_exists(path) \
			and FileAccess.file_exists(data_of(path).path_join("base/info.json"))


static func _steam_folders(system := OS.get_name()) -> Array[String]:
	var out: Array[String] = []
	if system == "Windows":
		out.append("C:/Program Files (x86)/Steam")
		return out
	for sub: String in STEAMS:
		out.append(OS.get_environment("HOME").path_join(sub))
	return out


static func _alone(system: String) -> Array[String]:
	var out: Array[String] = []
	if system == "Windows":
		out.append("C:/Program Files/Factorio".path_join(EXE))
		return out
	for sub: String in ALONE:
		out.append(OS.get_environment("HOME").path_join(sub).path_join("bin/x64/factorio"))
	out.append_array(["/opt/factorio/bin/x64/factorio", "/Applications/factorio.app/Contents/MacOS/factorio"])
	return out


## Steam's usual folder and the standalone ones first: asking the registry starts a program, which takes longer than
## all the rest together, so it is left for when nothing else was found.
static func _find(steams: Array[String], system := OS.get_name()) -> String:
	for steam in steams:
		var found := _in_steam(steam, system)
		if found != "":
			return found
	var servers := ""  # the download for servers only when there is no other, so that it can be said what it is
	for c in _alone(system):
		if FileAccess.file_exists(c):
			if not is_server_only(data_of(c)):
				return c
			servers = c if servers == "" else servers
	if system == "Windows" and OS.get_name() == "Windows":
		var output: Array = []
		if OS.execute(OS.get_environment("SystemRoot").path_join("System32/reg.exe"), ["query", "HKCU\\Software\\Valve\\Steam", "/v", "SteamPath"], output) == 0 and not output.is_empty():
			var m := RegEx.create_from_string("SteamPath\\s+REG_SZ\\s+(.+)").search(str(output[0]))
			if m != null:
				var found := _in_steam(m.get_string(1).strip_edges().replace("\\", "/"))
				return found if found != "" else servers
	return servers


static func _in_steam(steam: String, system := OS.get_name()) -> String:
	var libraries: Array[String] = [steam]
	var vdf := steam.path_join("steamapps/libraryfolders.vdf")
	if FileAccess.file_exists(vdf):
		libraries.append_array(library_paths(FileAccess.get_file_as_string(vdf)))
	for lib in libraries:
		for sub: String in _names([EXE, "bin/x64/factorio", "factorio.app/Contents/MacOS/factorio"], system):
			var c := lib.path_join("steamapps/common/Factorio").path_join(sub)
			if FileAccess.file_exists(c):
				return c
	return ""


## The folders in Steam's libraryfolders.vdf ("path"  "D:\\SteamLibrary").
static func library_paths(vdf: String) -> Array[String]:
	var out: Array[String] = []
	for m in RegEx.create_from_string("\"path\"\\s+\"([^\"]+)\"").search_all(vdf):
		out.append(m.get_string(1).replace("\\\\", "/"))
	return out


## Where Factorio keeps its own files: beside the install when its config-path.cfg says so (the zip package), then the
## system's folder.
func write_dirs() -> Array[String]:
	var dirs: Array[String] = []
	if _none():
		return dirs
	var program := exe()
	if program != "":
		var root := program.get_base_dir().path_join("../..").simplify_path()
		var cfg := root.path_join("config-path.cfg")
		if FileAccess.file_exists(cfg) and FileAccess.get_file_as_string(cfg).replace(" ", "") \
				.contains("use-system-read-write-data-directories=false"):
			dirs.append(root)
	var appdata := OS.get_environment("APPDATA").replace("\\", "/")
	if appdata != "":
		dirs.append(appdata.path_join("Factorio"))
	var home := OS.get_environment("HOME").replace("\\", "/")
	if home != "":
		var homes: Array = SANDBOXES.map(func(sub: String) -> String: return home.path_join(sub))
		homes = homes.filter(func(h: String) -> bool: return program.begins_with(h + "/")) + [home] \
			+ homes.filter(func(h: String) -> bool: return not program.begins_with(h + "/"))
		for h: String in homes:
			dirs.append(h.path_join(".factorio"))
		dirs.append(home.path_join("Library/Application Support/factorio"))
	return dirs


## The settings changed in Factorio itself, as {"section/key" of Zenith: value}. Zenith takes them as its defaults while
## [factorio] use_factorio_settings is on, so a setting nobody touched in Zenith may differ from Zenith's own default.
func game_settings() -> Dictionary:
	for dir in write_dirs():
		var file := dir.path_join("config/config.ini")
		if not FileAccess.file_exists(file):
			continue
		var stamp := "%s %d" % [file, FileAccess.get_modified_time(file)]
		if stamp != _game_settings_stamp:
			_game_settings_stamp = stamp
			_game_settings = values_from(FileAccess.get_file_as_string(file))
		return _game_settings
	return {}


## The same from config.ini's text: set lines only, a "; " line is Factorio's default.
static func values_from(text: String) -> Dictionary:
	var lines := {}
	var section := ""
	for raw in text.split("\n"):
		var line := raw.strip_edges()
		if line.begins_with("["):
			section = line.trim_prefix("[").trim_suffix("]")
		elif not line.begins_with(";") and line.find("=") > 0:
			lines[section + "/" + line.get_slice("=", 0).strip_edges()] = line.substr(line.find("=") + 1).strip_edges()
	var out := {}
	for name: String in GAME_SETTINGS:
		var raw := str(lines.get(name, ""))
		if raw in ["true", "false"]:
			out[GAME_SETTINGS[name]] = raw == "true"
		elif name.ends_with("-volume") and raw.is_valid_float():
			out[GAME_SETTINGS[name]] = clampf(raw.to_float(), 0.0, 1.0)
		elif name.ends_with("-interval") and raw.is_valid_int():
			out[GAME_SETTINGS[name]] = maxi(0, raw.to_int())
	var smoke := [str(lines.get("graphics/show-smoke", "")), str(lines.get("graphics/show-particles", ""))]
	if smoke.has("false") or smoke.has("true"):
		out["graphics/effects"] = not smoke.has("false")
	if lines.has("graphics/full-screen"):
		out["graphics/window_mode"] = "fullscreen" if str(lines["graphics/full-screen"]) == "true" else "windowed"
	if lines.has("graphics/color-filter"):
		var filter := str(lines["graphics/color-filter"])
		out["graphics/color_filter"] = filter if COLOR_FILTERS.has(filter) else "none"
	var scale := _ui_scale(lines)
	if scale != "":
		out["interface/ui_scale"] = scale
	return out


static func _ui_scale(lines: Dictionary) -> String:
	var custom := ""
	if lines.has("interface/ui-scale-mode"):
		if str(lines["interface/ui-scale-mode"]) != "custom":
			return "auto"
		custom = str(lines.get("interface/custom-ui-scale", "1"))
	elif lines.has("interface/automatic-ui-scale"):
		if str(lines["interface/automatic-ui-scale"]) == "true":
			return "auto"
		custom = str(lines.get("interface/ui-scale", "1"))
	if not custom.is_valid_float():
		return ""
	var best := ""
	for s: String in UI_SCALES:
		if best == "" or absf(s.to_float() - custom.to_float()) < absf(best.to_float() - custom.to_float()):
			best = s
	return best
