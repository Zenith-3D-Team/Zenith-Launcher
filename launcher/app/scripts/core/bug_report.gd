extends RefCounted
## Report a bug: the recent logs in one zip, and GitHub's new issue page with the text filled in. The launcher posts
## nothing: the player attaches the zip (a link can't) and presses Submit on GitHub. But the filled in text is in the page's
## address, so GitHub has it as soon as the page opens: what the player leaves out must not be in it either.
##
## Logs hold more than the bug: the user's folder and name in every path, the PC's name, other players' addresses. So
## each file is a copy with those taken out (redact()), the player sees every one as it will be sent, and leaves out
## any of them. A file that can't be read or cleaned is left out, never sent as it is.
##
## The rules are those of the game's reports (client/scripts/menu/report_clean.gd, whose words are put in too): keep the two
## alike. launcher/app/tests/data/report_samples.json has lines that both must clean to the same, letter for letter.

const Args := preload("res://scripts/core/args.gd")
const Installs := preload("res://scripts/core/installs.gd")
const Paths := preload("res://scripts/core/paths.gd")

const ISSUES := "https://github.com/Zenith-3D-Team/Zenith/issues"
## What a bug can be about: [id, what the player reads, a word for the issue's title, the logs that tell something about it].
## A log is meant by the beginning of its name in the zip; "zenith" is its last run, "zenith/" and "server/" all there are. The
## system goes with each. Nothing chosen, or OTHER: every log.
const OTHER := "other"
const ABOUT := [
	["crash", "Zenith crashed or closed by itself", "Crash", ["zenith/", "server/"]],
	["looks", "Something looks wrong", "Looks", ["zenith"]],
	["slow", "It is slow or stutters", "Slow", ["zenith", "server"]],
	["play", "Building, controls or menus", "Playing", ["zenith", "server"]],
	["world", "Loading or saving a world", "World", ["zenith/", "server/", "launcher"]],
	["friends", "Playing with others", "Multiplayer", ["zenith", "server", "factorio"]],
	["mods", "Add-ons, model packs or Factorio mods", "Add-ons and mods", ["zenith", "server", "launcher"]],
	["sound", "Sound or music", "Sound", ["zenith"]],
	["launcher", "This launcher", "Launcher", ["launcher"]],
	[OTHER, "Something else", "", []],
]
const EARLIER_LOGS := 2  # Zenith's runs before the last one: the crash may have been one of them
const SYSTEM := "system.txt"  # its name among files(): the versions and what the computer is
## Windows opens no address over 2083 characters, GitHub none over about 8000.
const URL_LIMIT_WINDOWS := 2000
const URL_LIMIT := 7000
## Of a longer log the start (versions, hardware, mods) and the end (what happened) are kept.
const KEEP_START := 1024 * 1024
const KEEP_END := 7 * 1024 * 1024
const REST := "… (the rest is in the zip)"
const REMOVED := "<removed>"
## A shorter word is no password that could be looked for in a whole log.
const SECRET_MIN := 4
## Names of users and computers that are ordinary words in a log, and those a Linux gives every computer.
const PLAIN_NAMES := ["user", "users", "admin", "administrator", "player", "root", "steam", "factorio", "zenith", "game", "default", "public", "home", "godot",
	"localhost", "linux", "ubuntu", "debian", "fedora", "arch", "archlinux", "mint", "manjaro", "bazzite", "steamdeck"]

## A host in a line of Zenith's log, or after an option.
const NAMED_HOST := "(?:menu: connecting to |menu: (?:no )?local RCON at |menu: RCON through the relay at |menu: in the game \\(|bridge: relay at |--mp-connect[\"']?[\\s=]+[\"']?|--menu-connect=|--factorio-host=|--host=)([^\\s,\"')]+(?=:\\d+)|[^\\s,\"')]+)"
## A value: quoted (the quotes escaped or not, the closing one maybe cut off) or up to the next space.
const VALUE := "(\\\\+\"[^\"\\r\\n]*\"?|\\\\+'[^'\\r\\n]*'?|\"(?:[^\"\\\\\\r\\n]|\\\\.)*\"?|'[^'\\r\\n]*'?|[^\\s\"']+)"
## The option and its value in quotes together, and each by itself: with a space, "=", or as a list's next entry.
const OPTION_QUOTED := "(?i)(\"--?rcon-password[= ])([^\"\\r\\n]+)"
const OPTION := "(?i)(--?rcon-password(?:\\\\*[\"'])?(?:\\s*[=,:]\\s*|\\s+))" + VALUE
const NAMED_SECRET := "(?i)((?:password|passwd|token|secret)(?:\\\\*[\"'])?(?:\\s*[=:]\\s*|\\s+(?=\\\\*[\"'])))" + VALUE
const VERSION_BEFORE := "(?i)\\b(?:versions?|driver|build|release|ver|api|factorio|zenith|mods?|dlss|fsr|streamline|runtime|windows|linux|vulkan|opengl|direct3d|nvidia|amd|intel|mesa|sdk|dll|v)[\"']?[ :=(]*v?$"

var app: Object
var problem := ""  # why make() returned ""
var left_out: Array[String] = []  # what the last make() didn't put in, by the names in the zip
## Where to look; tests put their own in.
var zenith_logs := ""
var server_dir := ""
var factorio_dir := ""
var launcher_logs := ""
var out_dir := ""
var who := {}  # {home, user, pc}
## What the program knows and redact() needs. Asked on the main thread only: a log is cleaned on another, and may still be when
## the program is closed.
var _server := ""
var _last_address := ""
var _log_files: Array[String] = []  # the logs there are, as kinds() last found them
var _learned := {}  # path -> {stamp, known}: what a log names, so that it is read for that only once
var _lock := Mutex.new()  # for _learned: logs are cleaned on other threads


func setup(a: Object) -> void:
	app = a
	zenith_logs = Paths.zenith_logs_dir()
	launcher_logs = ProjectSettings.globalize_path("user://logs")
	out_dir = Paths.cache_dir().path_join("bug-reports") if Args.value("--cache-dir=") != "" else ProjectSettings.globalize_path("user://bug-reports")
	var home := OS.get_environment("USERPROFILE") if OS.get_name() == "Windows" else OS.get_environment("HOME")
	who = {"home": home, "user": _first([OS.get_environment("USERNAME"), OS.get_environment("USER"), home.replace("\\", "/").get_file()]),
		"pc": pc_name([OS.get_environment("COMPUTERNAME"), OS.get_environment("HOSTNAME"), _line_of("/proc/sys/kernel/hostname"), _line_of("/etc/hostname")])}


## The first of these, without the network's name after it ("mine.lan"). Few Linux systems tell a program in HOSTNAME.
static func pc_name(values: Array) -> String:
	return _first(values).get_slice(".", 0)


static func _line_of(file: String) -> String:
	var f := FileAccess.open(file, FileAccess.READ) if FileAccess.file_exists(file) else null
	return f.get_line().strip_edges() if f != null else ""


static func _first(values: Array) -> String:
	for v: String in values:
		if v != "":
			return v
	return ""


## Whether a file of files() goes with a bug about `about` ("" for not said), before the player changes anything. `all`:
## files(), where the last run of a kind comes first.
static func suits(about: String, name: String, all: Array) -> bool:
	var logs: Array = _about(about)[3]
	if name == SYSTEM or logs.is_empty():
		return true
	var folder := name.get_slice("/", 0)
	if logs.has(folder + "/"):
		return true
	var first := all.filter(func(f: Dictionary) -> bool: return str(f["name"]).get_slice("/", 0) == folder)
	return logs.has(folder) and not first.is_empty() and str(first[0]["name"]) == name


static func _about(id: String) -> Array:
	for a: Array in ABOUT:
		if a[0] == id:
			return a
	return ["", "", "", []]


# --- what goes in --------------------------------------------------------------------------------------------------

## The files there are to send: [{name (in the zip), title, path ("" and its text for one made here), size}].
func files() -> Array:
	var out: Array = []
	for kind: Dictionary in kinds():
		out.append_array((kind["runs"] as Array).filter(func(r: Dictionary) -> bool: return str(r["state"]) == ""))
	return out


## The same by what wrote them, for looking through them: [{id, title, about, runs: [a file as in files(), with what stops it
## from being read in `state` ("", "missing", "empty" or "locked") and when it began and ended in `from` and `to` (unix time, 0: not
## known)]}]. The last run is the first, and there is always one.
func kinds() -> Array:
	_ask()
	var system := system_text()
	var out: Array = [{"id": "system", "title": "System", "about": "Versions, system and graphics card", "runs": [
		{"name": SYSTEM, "title": "Versions, system and graphics card", "path": "", "text": system, "size": system.length(), "state": "", "from": 0, "to": 0}]}]
	var runs: Array = []
	var logs := _logs(zenith_logs)
	for i in clampi(logs.size(), 1, EARLIER_LOGS + 1):
		var file := logs[i] if i < logs.size() else "godot.log"
		var run := _run(zenith_logs.path_join(file), "zenith/" + file, "Zenith's last run" if i == 0 else "Zenith, %s" % ["the run before", "two runs before"][i - 1])
		# An old log has the time in its name at which the next run began, and moved it away.
		run["from"] = _moved(logs[i + 1]) if i + 1 < logs.size() else 0
		if i > 0:
			run["to"] = _moved(file)
		runs.append(run)
	out.append({"id": "zenith", "title": "Zenith", "about": "What Zenith wrote", "runs": runs})
	runs = [_run(_server.path_join("factorio-current.log"), "server/factorio-current.log", "Factorio's server, last run")]
	if FileAccess.file_exists(_server.path_join("factorio-previous.log")):
		runs.append(_run(_server.path_join("factorio-previous.log"), "server/factorio-previous.log", "Factorio's server, the run before"))
	out.append({"id": "server", "title": "Server", "about": "What Factorio wrote while it ran your world for Zenith", "runs": runs})
	var own := _factorio_dir()
	out.append({"id": "factorio", "title": "Your Factorio", "about": "What your own Factorio wrote", "runs": [
		_run(own.path_join("factorio-current.log") if own != "" else "", "factorio/factorio-current.log", "Your own Factorio, last run")]})
	var mine := _logs(launcher_logs)
	var file := mine[0] if not mine.is_empty() else "godot.log"
	out.append({"id": "launcher", "title": "Launcher", "about": "What this launcher wrote", "runs": [_run(launcher_logs.path_join(file), "launcher/" + file, "This launcher")]})
	var there: Array[String] = []
	for kind: Dictionary in out:
		for r: Dictionary in kind["runs"]:
			if str(r["state"]) == "" and str(r["path"]) != "":
				there.append(str(r["path"]))
	_log_files = there  # a new list: a worker may be going through the old one
	return out


## Godot's logs in a folder, the last run first: godot.log, then godot<date>.log.
static func _logs(dir: String) -> Array[String]:
	var out: Array[String] = []
	for f in DirAccess.get_files_at(dir) if DirAccess.dir_exists_absolute(dir) else PackedStringArray():
		if f.begins_with("godot") and f.ends_with(".log") and f != "godot.log":
			out.append(f)
	out.sort()
	out.reverse()
	if FileAccess.file_exists(dir.path_join("godot.log")):
		out.push_front("godot.log")
	return out


static func _run(path: String, name: String, title: String) -> Dictionary:
	var out := {"name": name, "title": title, "path": path, "size": 0, "state": "missing", "from": 0, "to": 0}
	if path == "" or not FileAccess.file_exists(path):
		return out
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		out["state"] = "locked"
		return out
	out["size"] = f.get_length()
	out["state"] = "" if f.get_length() > 0 else "empty"
	out["to"] = FileAccess.get_modified_time(path)
	# Factorio begins with the day and time: "   0.001 2026-01-02 10:00:00; Factorio 2.1.25 (build ...".
	var began := RegEx.create_from_string("^\\s*\\d+\\.\\d+ (\\d{4}-\\d\\d-\\d\\d) (\\d\\d:\\d\\d:\\d\\d);").search(f.get_buffer(80).get_string_from_ascii())
	if began != null:
		out["from"] = _unix(began.get_string(1) + "T" + began.get_string(2))
	return out


## The time in the name of one of Godot's old logs, 0 without one.
static func _moved(file: String) -> int:
	return _unix(file.trim_prefix("godot").trim_suffix(".log").replace(".", ":"))


## A time as this computer's clock showed it.
static func _unix(local: String) -> int:
	if RegEx.create_from_string("^\\d{4}-\\d\\d-\\d\\dT\\d\\d:\\d\\d:\\d\\d$").search(local) == null:
		return 0
	return int(Time.get_unix_time_from_datetime_string(local)) - int(Time.get_time_zone_from_system().get("bias", 0)) * 60


func _ask() -> void:
	if OS.get_thread_caller_id() != OS.get_main_thread_id():
		return
	var zenith: Object = app.get("zenith")
	var address := str(zenith.call("get_value", "factorio", "last_address", "")) if zenith != null else ""
	var given := str(zenith.call("get_value", "factorio", "server_data", "")) if zenith != null and server_dir == "" else server_dir
	var server := given if given != "" else Paths.zenith_user_dir().path_join("server-data")
	if address != _last_address or server != _server:  # a worker may be reading them
		_last_address = address
		_server = server


## Where the player's own Factorio writes, "" when it isn't known.
func _factorio_dir() -> String:
	if factorio_dir != "":
		return factorio_dir
	var factorio: Object = app.get("factorio")
	var saves := str(factorio.call("saves_dir")) if factorio != null else ""
	return saves.get_base_dir() if saves != "" else ""


func zenith_version() -> String:
	var installs: Object = app.get("installs")
	return str((installs.call("current") as Dictionary).get("version", "")) if installs != null else ""


## The names of the add-ons that are on.
func addons_on() -> PackedStringArray:
	var out := PackedStringArray()
	var addons: Object = app.get("addons")
	for a: Dictionary in (addons.call("list") if addons != null else []):
		if bool(a.get("on", false)):
			out.append(str(a.get("name", a.get("id", ""))))
	return out


func system_text() -> String:
	var factorio: Object = app.get("factorio")
	var game := str(factorio.call("version")) if factorio != null else ""
	var zenith := zenith_version()
	return "\n".join([
		"Zenith " + (zenith if zenith != "" else "not installed"),
		"Launcher " + str(ProjectSettings.get_setting("application/config/version", "?")),
		"Factorio " + (game if game != "" else "not found"),
		"%s %s" % [OS.get_name(), OS.get_version()] if OS.get_name() == "Windows" else linux_name(OS.get_name(), OS.get_distribution_name(),
			OS.get_version(), OS.get_environment("XDG_CURRENT_DESKTOP"), OS.get_environment("XDG_SESSION_TYPE")),
		"CPU: %s, %d threads" % [OS.get_processor_name(), OS.get_processor_count()],
		"Memory: %.0f GB" % (int(OS.get_memory_info().get("physical", 0)) / 1073741824.0),
		"Graphics: %s (%s)" % [RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_vendor()],
	]) + "\n"


## "Linux, Ubuntu 24.04.1 LTS, GNOME (wayland)". `version` is the kernel's day and time where a system has none of its own.
static func linux_name(system: String, distribution: String, version: String, desktop: String, session: String) -> String:
	var out := system
	if distribution != "" and distribution != system:
		out += ", " + distribution
	if version != "" and version[0].is_valid_int() and not distribution.contains(version):
		out += " " + version
	return out + ", %s (%s)" % [desktop if desktop != "" else "unknown desktop", session if session != "" else "unknown session"]


# --- taking the private parts out ----------------------------------------------------------------------------------

## `text` without the user's folder and name, the PC's name, passwords, and the internet addresses of players and servers;
## "" when it can't be cleaned. For what the player wrote: the logs are not read for it here, what they named before counts.
func redact(text: String) -> String:
	var out: Variant = clean(text, _known(false))
	return out if out is String else ""


## `text` without all that and what `known` names, null when that didn't work.
func clean(text: String, known: Dictionary) -> Variant:
	if bool(known["broken"]):
		return null
	if text == "":
		return ""
	_learn(text, known)
	var out := _without_passwords(text, known)
	out = _without_names(out, known)
	out = _without_addresses(out, known)
	var left := out.replace(REMOVED, "")
	if bool(known["broken"]) or out == "" or (known["secrets"] as Array).any(func(s: String) -> bool: return left.contains(s)):
		return null
	return out


static func _nothing_known() -> Dictionary:
	return {"secrets": [], "hosts": {}, "broken": false}  # secrets: the longest first, one may be the start of another


## What has to go from every file, because one of them names it: the server's password, the server joined last, and what
## the logs say. `read`: reads those it hasn't yet (on a worker, or where the zip is waited for); else only what it has.
func _known(read: bool) -> Dictionary:
	_ask()
	var known := _nothing_known()
	var password: Variant = _password_in(_server.path_join("rcon-password.txt"))
	if password is String:
		_know(known, password)
	else:
		known["broken"] = true  # nothing can be called clean without it
	_add_host(known["hosts"], _last_address)
	for path in _log_files:
		var found: Variant = _found_in(path, read)
		if found is Dictionary:
			for secret: String in found["secrets"]:
				_know(known, secret)
			(known["hosts"] as Dictionary).merge(found["hosts"])
			known["broken"] = bool(known["broken"]) or bool(found["broken"])
	return known


## The password in a file, "" without the file, null when it is there and can't be read.
func _password_in(file: String) -> Variant:
	if not FileAccess.file_exists(file):
		return ""
	var f := FileAccess.open(file, FileAccess.READ)
	return f.get_as_text().trim_prefix("\ufeff").strip_edges() if f != null else null


## What one log names, null when it can't be read (then it isn't sent either) or hasn't been and isn't to be now.
func _found_in(path: String, read: bool) -> Variant:
	_lock.lock()
	var had: Dictionary = _learned.get(path, {})
	_lock.unlock()
	var f := FileAccess.open(path, FileAccess.READ)
	var stamp := "%d %d" % [FileAccess.get_modified_time(path), f.get_length()] if f != null else ""
	if not had.is_empty() and (not read or str(had["stamp"]) == stamp):
		return had["known"]
	if not read:
		return null
	var text: Variant = _read_log(path)
	if not text is String:
		return null
	var found := _nothing_known()
	_learn(text, found)
	_lock.lock()
	_learned[path] = {"stamp": stamp, "known": found}
	_lock.unlock()
	return found


static func _know(known: Dictionary, secret: String) -> void:
	if secret.length() < SECRET_MIN or secret.begins_with("<"):
		return
	var secrets: Array = known["secrets"]
	for form: String in [secret, secret.json_escape(), secret.uri_encode()]:
		if not secrets.has(form):
			secrets.append(form)
	secrets.sort_custom(func(a: String, b: String) -> bool: return a.length() > b.length())


## The passwords and hosts that `text` names.
static func _learn(text: String, known: Dictionary) -> void:
	for pattern: String in [OPTION_QUOTED, OPTION]:
		for m in _re(pattern, known).search_all(text):
			var value := _bare(m.get_string(2))
			if not value.begins_with("--"):  # (an option without a value)
				_know(known, value)
	# Zenith's own lines that name a server (client front_end.gd, bridge.gd), and the options of Factorio, Zenith and the launcher.
	for m in _re(NAMED_HOST, known).search_all(text):
		_add_host(known["hosts"], m.get_string(1))


## A value without its quotes.
static func _bare(value: String) -> String:
	var v := value.lstrip("\\")
	for quote: String in ["\"", "'"]:
		if v.begins_with(quote):
			var closed := v.length() > 1 and v.ends_with(quote)
			v = v.substr(1, v.length() - (2 if closed else 1))
			return v.rstrip("\\") if value.begins_with("\\") else v.c_unescape() if v.contains("\\\"") else v
	return v


static func _without_passwords(text: String, known: Dictionary) -> String:
	var out := text
	for secret: String in known["secrets"]:
		out = out.replace(secret, REMOVED)
		# A log cut off in the middle of it.
		for n in range(secret.length() - 1, SECRET_MIN - 1, -1):
			if out.ends_with(secret.left(n)):
				out = out.left(out.length() - n) + REMOVED
			if out.begins_with(secret.right(n)):
				out = REMOVED + out.substr(n)
	for pattern: String in [OPTION_QUOTED, OPTION, NAMED_SECRET]:
		out = _sub(out, pattern, "$1" + REMOVED, known)
	return out


func _without_names(text: String, known: Dictionary) -> String:
	var out := text
	var home := str(who.get("home", "")).replace("\\", "/").trim_suffix("/")
	# The home folder as it is, with either slash, doubled in JSON or not, in any case.
	if home.length() > 3:
		var parts := PackedStringArray()
		for p in home.split("/"):
			parts.append(_escaped(p))
		out = _sub(out, "(?i)" + "[\\\\/]+".join(parts) + "(?![\\w.-])", "%USERPROFILE%" if home.contains(":") else "/home/<user>", known)
	# Anybody's: another account's folder, the same one seen from WSL or a server, a short name (NAME~1). A name may have
	# spaces when the path goes on after it.
	const NAME := "(?!%|<)(?:[^\\\\/\\r\\n\"'<>|:*?,;)]{1,64}(?=[\\\\/])|[^\\\\/\\s\"'<>|:*?,;)]+)"
	out = _sub(out, "(?i)\\b[a-z]:[\\\\/]+users[\\\\/]+" + NAME, "%USERPROFILE%", known)
	out = _sub(out, "(?i)([\\\\/]users[\\\\/]+)" + NAME, "$1<user>", known)
	out = _sub(out, "(?i)([\\\\/]home[\\\\/]+)(?!%|<)[^\\\\/\\s\"'<>|:*?,;)]+", "$1<user>", known)
	# Linux puts a USB drive at /media/<user>/ or /run/media/<user>/.
	out = _sub(out, "(?i)(?<![\\w.-])((?:/run)?/media/)(?!<)[^\\/\\s\"'<>|:*?,;)]+", "$1<user>", known)
	for n: Array in [[who.get("user", ""), "<user>"], [who.get("pc", ""), "<pc>"]]:
		var name := str(n[0])
		if name.length() >= 3 and not PLAIN_NAMES.has(name.to_lower()):
			out = _sub(out, "(?i)(?<![A-Za-z0-9])" + _escaped(name) + "(?![A-Za-z0-9])", str(n[1]), known)
	return out


## The internet addresses of players and servers, and the names of the servers Zenith was connected to. This computer's
## and the home network's stay: they say nothing about anybody, and often what is wrong.
static func _without_addresses(text: String, known: Dictionary) -> String:
	var hosts: Dictionary = known["hosts"]
	var out := text
	if not hosts.is_empty():  # all in one go: a long log can name hundreds
		var any := PackedStringArray(hosts.keys().map(func(host: String) -> String: return _escaped(host)))
		out = _sub(out, "(?i)(?<![\\w.-])(?:" + "|".join(any) + ")(?![\\w-]|\\.\\w)", "<address>", known)
	out = _replace_some(out, "(?i)(?<![\\w:.])(?:[0-9a-f]{0,4}:){2,7}(?:(?:\\d{1,3}\\.){3}\\d{1,3}|[0-9a-f]{0,4})(?![\\w:])", _is_public_v6, known)
	return _replace_some(out, "(?<![\\w.-])(?:\\d{1,3}\\.){3}\\d{1,3}(?![\\w-]|\\.\\w)", _is_public_v4, known)


## Notes the host of "host", "host:port", "[v6]:port" or a v6 address, unless it is local.
static func _add_host(hosts: Dictionary, address: String) -> void:
	var host := address.strip_edges()
	if host.begins_with("["):
		host = host.get_slice("]", 0).trim_prefix("[")
	elif host.count(":") == 1:
		host = host.get_slice(":", 0)
	if host.length() < 3 or host.is_valid_int() or host.to_lower() == "localhost" or host.begins_with("<"):
		return
	if host.is_valid_ip_address() and not (_public_v6(host) if host.contains(":") else _public_v4(host)):
		return
	hosts[host] = true


## `pattern`'s matches that `wanted` says yes to (text, where it starts, where it ends) become <address>.
static func _replace_some(text: String, pattern: String, wanted: Callable, known: Dictionary) -> String:
	var parts := PackedStringArray()
	var at := 0
	for m in _re(pattern, known).search_all(text):
		if bool(wanted.call(text, m.get_start(), m.get_end())):
			parts.append(text.substr(at, m.get_start() - at))
			parts.append("<address>")
			at = m.get_end()
	if at == 0:
		return text
	parts.append(text.substr(at))
	return "".join(parts)


static func _is_public_v6(text: String, from: int, to: int) -> bool:
	return _public_v6(text.substr(from, to - from))


static func _public_v6(address: String) -> bool:
	var a := address.to_lower()
	if not a.is_valid_ip_address() or not (a.contains("::") or a.count(":") == 7):  # 12:34:56 is a time
		return false
	if a.contains("."):  # ::ffff:127.0.0.1
		return _public_v4(a.get_slice(":", a.count(":")))
	if RegEx.create_from_string("\\d").search(a) == null:  # Add::Face is code
		return false
	return a != "::1" and not a.begins_with("fe80:") and RegEx.create_from_string("^f[cd][0-9a-f]{2}:").search(a) == null


## Four numbers with dots are also a version. With a port they are an address; without one, what stands before decides.
static func _is_public_v4(text: String, from: int, to: int) -> bool:
	var address := text.substr(from, to - from)
	if not _public_v4(address):
		return false
	if RegEx.create_from_string("^:\\d{2,5}(?!\\d)").search(text.substr(to, 7)) != null:
		return true
	if address.begins_with("2.0.") or address.begins_with("2.1."):  # Factorio's versions
		return false
	var before := text.substr(maxi(0, from - 24), mini(from, 24))
	return RegEx.create_from_string(VERSION_BEFORE).search(before) == null


static func _public_v4(address: String) -> bool:
	var n := PackedInt32Array()
	for part in address.split("."):
		n.append(int(part))
		if part.length() > 3 or n[-1] > 255:
			return false
	return n.size() == 4 and not (n[0] in [0, 10, 127] or n[0] >= 224 or (n[0] == 192 and n[1] == 168) or (n[0] == 169 and n[1] == 254)
		or (n[0] == 172 and n[1] >= 16 and n[1] <= 31))


static func _re(pattern: String, known: Dictionary) -> RegEx:
	var re := RegEx.create_from_string(pattern)
	if re == null or not re.is_valid():
		known["broken"] = true
		return RegEx.create_from_string("(?!)")
	return re


static func _sub(text: String, pattern: String, by: String, known: Dictionary) -> String:
	var out := _re(pattern, known).sub(text, by, true)
	if out == "" and text != "":  # how RegEx says that it gave up
		known["broken"] = true
	return out


static func _escaped(words: String) -> String:
	return RegEx.create_from_string("([\\\\.^$|?*+()\\[\\]{}])").sub(words, "\\$1", true)


## One file as it will be in the zip, null when it can't be read or cleaned.
func text_of(file: Dictionary) -> Variant:
	var known := _known(true)
	var text: Variant = str(file["text"]) if file.has("text") else _read_log(str(file["path"]))
	return clean(text, known) if text is String else null


## A log as it is, null when it can't be read. Only for clean() and what it learns from.
static func _read_log(file: String) -> Variant:
	var f := FileAccess.open(file, FileAccess.READ)
	if f == null:
		return null
	var size := f.get_length()
	if size <= KEEP_START + KEEP_END:
		var bytes := f.get_buffer(size)
		return _decoded(bytes) if bytes.size() == size else null
	# Whole lines at the cut, so no half of a path or password gets past clean().
	var start := f.get_buffer(KEEP_START)
	f.seek(size - KEEP_END)
	var end := f.get_buffer(KEEP_END)
	if start.size() != KEEP_START or end.is_empty():
		return null
	var last := start.rfind(10)
	var first := end.find(10)
	return _decoded(start.slice(0, last + 1)) + "\n(%d MB left out here)\n\n" % ((size - KEEP_START - KEEP_END) / 1048576) \
		+ (_decoded(end.slice(first + 1)) if first >= 0 else "")


## Without what isn't text. A power cut leaves zeros in a log: get_string_from_utf8() stops at the first, and they would
## split a word that is looked for. So what stands between them is decoded piece by piece and joined without them.
static func _decoded(bytes: PackedByteArray) -> String:
	if bytes.find(0) < 0:
		return bytes.get_string_from_utf8().replace("\ufffd", "")
	var parts := PackedStringArray()
	var at := 0
	while at < bytes.size():
		var zero := bytes.find(0, at)
		if zero < 0:
			zero = bytes.size()
		if zero > at:
			parts.append(bytes.slice(at, zero).get_string_from_utf8())
		at = zero + 1
	return "".join(parts).replace("\ufffd", "")


# --- the report ----------------------------------------------------------------------------------------------------

## Writes the zip and returns its path, "" when it couldn't (`problem` says why). `details`: {what, expected, how,
## version, addons, about: an id of ABOUT, files: the names from files() to put in (all without it)}. Awaited: the work is off the main thread.
func make(details: Dictionary) -> String:
	problem = ""
	left_out = []
	var take: Array = [{"name": "report.txt", "path": "", "text": report_text(details, "")}]
	for f: Dictionary in files():
		if _wanted(details, str(f["name"])):
			take.append(f)
	DirAccess.make_dir_recursive_absolute(out_dir)
	var stamp := Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
	var path := out_dir.path_join("zenith-bug-report-%s.zip" % stamp)
	if not bool(await Installs.on_worker(_write.bind(path, take))):
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
		problem = "The zip couldn't be written to %s. Check that the disk isn't full." % out_dir
		return ""
	return path


func _write(path: String, take: Array) -> bool:
	var zip := ZIPPacker.new()
	if zip.open(path) != OK:
		return false
	var ok := true
	var count := 0
	var out_of_it: Array[String] = []
	for f: Dictionary in take:
		var text: Variant = text_of(f)
		if not text is String:
			out_of_it.append(str(f["name"]))
			continue
		if text == "":
			continue  # emptied meanwhile
		count += 1
		ok = ok and zip.start_file(str(f["name"])) == OK and zip.write_file(str(text).to_utf8_buffer()) == OK
		zip.close_file()
	ok = zip.close() == OK and ok
	left_out = out_of_it
	if Paths.disk.is_valid():
		Paths.disk.call(path)
	var back := ZIPReader.new()  # Paths.write_file() says why it is looked at again: its list of files comes last
	return ok and back.open(path) == OK and Array(back.get_files()).filter(func(n: String) -> bool: return not n.ends_with("/")).size() == count


static func _wanted(details: Dictionary, file: String) -> bool:
	return not details.has("files") or (details["files"] as Array).has(file)


## The issue's text, with the headings of the repository's bug report form. The versions and the computer are in it only
## when system.txt goes along, and the add-ons only when the player left them in their field.
func report_text(details: Dictionary, zip_name: String) -> String:
	var said := func(key: String) -> String:
		return str(details.get(key, "")).strip_edges()
	var addons := str(said.call("addons"))
	var about := str(_about(str(details.get("about", "")))[1])
	var body := ("**Kind of bug:** %s\n\n" % about if about != "" else "") + "**What happened**\n%s\n\n**What you expected**\n%s\n\n**How to make it happen** (if you know)\n%s\n\n" \
			% [said.call("what"), said.call("expected"), said.call("how")]
	if _wanted(details, SYSTEM):
		body += "**Versions:** Zenith %s, %s\n" % [said.call("version"), ", ".join(system_text().strip_edges().split("\n").slice(1))]
	if addons != "":
		body += "**Add-ons on:** %s\n" % addons
	if zip_name != "":
		body += "\n**Logs:** drag `%s` here.\n" % zip_name
	return body


## GitHub's new issue page with the title and text filled in. Texts too long for an address are cut in it; they are
## whole in the zip's report.txt.
func issue_url(details: Dictionary, zip_name: String) -> String:
	return str(issue(details, zip_name)["url"])


## {url, cut: the texts were too long for the address}
func issue(details: Dictionary, zip_name: String, limit := 0) -> Dictionary:
	if limit <= 0:
		limit = URL_LIMIT_WINDOWS if OS.get_name() == "Windows" else URL_LIMIT
	var d := details.duplicate()
	var title := redact(str(d.get("what", "")).strip_edges().get_slice("\n", 0))
	var word := str(_about(str(d.get("about", "")))[2])
	if word != "" and title != "":
		title = "%s: %s" % [word, title]
	if title.length() > 80:
		title = title.left(79).strip_edges() + "…"
	var cut := false
	while true:
		var url := "%s/new?labels=bug&title=%s&body=%s" % [ISSUES, title.uri_encode(), redact(report_text(d, zip_name)).uri_encode()]
		if url.length() <= limit:
			return {"url": url, "cut": cut}
		cut = true
		# The longest of the texts gets shorter until it fits. 9: what one character can take in an address.
		var longest := "what"
		for key: String in ["expected", "how", "addons"]:
			if str(d.get(key, "")).length() > str(d.get(longest, "")).length():
				longest = key
		var was := str(d.get(longest, "")).trim_suffix(REST + "\n```").trim_suffix(REST)
		if was == "":
			return {"url": ISSUES + "/new?labels=bug", "cut": true}
		was = was.left(was.length() - maxi(4, (url.length() - limit) / 9)) + REST if was.length() > 24 else ""
		# Lines of a log that are cut in the middle: without their end mark the rest of the report would be part of them.
		d[longest] = was + ("\n```" if was.count("```") % 2 == 1 else "")
	return {}


## The page where known problems can be looked for: with the words of `what` when there are some.
static func search_url(words := "") -> String:
	return ISSUES + "?q=" + ("is:issue " + words.strip_edges().left(100)).strip_edges().uri_encode()
