extends RefCounted
## Zenith's releases on GitHub, and installing one: download, check the SHA-256 GitHub publishes for the file (net.gd),
## check the names in the zip, unpack beside the other versions, and only then switch to it. Until the last step the
## version in use stays as it is, and it stays installed after it too: going back is choosing it again.
##
## A release is {version, title, notes, published (unix), url, prerelease, asset: {name, url, size, sha256}}; `asset` is
## {} when it has none for this system.

const Installs := preload("res://scripts/core/installs.gd")
const Net := preload("res://scripts/core/net.gd")
const Paths := preload("res://scripts/core/paths.gd")

const URL := "https://api.github.com/repos/Zenith-3D-Team/Zenith/releases?per_page=30"
## The launcher's own releases, in a repository of their own: the one place that names it. Its look for a newer launcher, where
## it takes one from (self_update.gd) and the page the button opens all come from here.
const LAUNCHER_REPO := "Zenith-3D-Team/Zenith-Launcher"
const LAUNCHER_URL := "https://api.github.com/repos/" + LAUNCHER_REPO + "/releases?per_page=10"
const LAUNCHER_PAGE := "https://github.com/" + LAUNCHER_REPO + "/releases/"
const ACCEPT := "application/vnd.github+json"
const FRESH_FOR := 30 * 60  # seconds before a page that is opened again asks again by itself
const PARTIAL := ".partial-"
const DLSS := "vendor/nvidia"
const DLSS_FILES := ["nvngx_dlss.dll", "sl.common.dll", "sl.dlss.dll", "nvngx_dlss.license.txt"]  # NVIDIA's own, which the player adds (dlss.gd)
const DLSS_OURS := "zenith-sl-manifest.txt"  # beside them: what came with that Zenith. 0.3.2 and 0.3.3 had sl.*.dll of our own build
## Zenith's own look packs, which 0.3.2 and 0.3.3 came with: not the player's, so a new version doesn't take them over.
const OLD_DOWNLOAD_PACKS := ["cozy.zip", "grimindustrial.zip"]
const STOPPED := "The download was cancelled. What was downloaded so far is kept, and installing again goes on from there."

signal changed
signal _answered

var app: Object
## What the running install is doing ("Downloading", "Unpacking"...), or "".
var step := ""
var job: Net.Job  # the download of the version being installed, while there is one
## Why the last install didn't work, or "".
var error := ""
var _list: Array = []
var launcher_url := LAUNCHER_URL  # (tests: a server on this computer)
var launcher_page := LAUNCHER_PAGE
var _launcher := {}  # the newest launcher
var _asking_launcher := false
var _asked_at := 0
var _asking := false
var _asked_manual := false
var _answer := ""  # what the last request went wrong with, or ""


func setup(a: Object) -> void:
	app = a
	var kept: PackedByteArray = (app.get("net") as Object).call("kept_body", URL)
	if not kept.is_empty():
		_list = parse(JSON.parse_string(kept.get_string_from_utf8()), Paths.platform())
	kept = (app.get("net") as Object).call("kept_body", launcher_url)
	if not kept.is_empty():
		_launcher = parse_launcher(JSON.parse_string(kept.get_string_from_utf8()), Paths.platform(), launcher_page)
	refresh.call_deferred(false)


## Asks GitHub again; not `manual`: only when the player chose automatic checks, and not twice in half an hour. "" or,
## when the player asked, what went wrong.
func refresh(manual := false) -> String:
	while _asking:  # one request at a time; its answer is this one's too, unless it wasn't allowed to ask and this one is
		await _answered
		if not manual or _asked_manual or _answer == "":
			return _said(manual)
	var now := int(Time.get_unix_time_from_system())
	if not manual and now - _asked_at < FRESH_FOR:
		return ""
	_asking = true
	_asked_manual = manual
	_ask_launcher(manual)
	var net: Object = app.get("net")
	var r: Dictionary = await net.call("fetch_json", URL, manual, ACCEPT)
	_answer = str(r["error"])
	if bool(r["ok"]) and r["data"] is Array:
		_list = parse(r["data"], Paths.platform())
		if _answer == "" and not bool(r["cached"]):
			_asked_at = now
	_asking = false
	changed.emit()
	_answered.emit()
	return _said(manual)


func _said(manual: bool) -> String:
	return "The list of releases couldn't be updated: %s." % _answer if manual and _answer != "" else ""


## Beside the other, and nobody waits for it. When it can't be reached, that is said nowhere: the launcher goes on as it is.
func _ask_launcher(manual: bool) -> void:
	if _asking_launcher:
		return
	_asking_launcher = true
	var r: Dictionary = await (app.get("net") as Object).call("fetch_json", launcher_url, manual, ACCEPT)
	_asking_launcher = false
	if bool(r["ok"]) and r["data"] is Array:
		_launcher = parse_launcher(r["data"], Paths.platform(), launcher_page)
		changed.emit()


## Why GitHub didn't give the list the last time it was asked: "" when it did (or nothing was asked yet), "offline" when
## the launcher may not ask, else the reason.
func answer() -> String:
	return _answer


## Newest first.
func list() -> Array:
	return _list


## The newest launcher there is a download of for this system, {version, url: its page, notes, asset: as a release's, but {}
## when it isn't where the launcher takes one from or has no SHA-256}, or {}.
func launcher() -> Dictionary:
	return _launcher


## The newest finished release there is a download of for this system, or {}.
func newest() -> Dictionary:
	for r: Dictionary in _list:
		if not bool(r["prerelease"]) and not (r["asset"] as Dictionary).is_empty():
			return r
	return {}


## Is GitHub being asked for the list just now?
func asking() -> bool:
	return _asking


## For a player whose Zenith the launcher only found (installs.found_elsewhere()): newest() when it is newer than that one, or
## when nobody can tell that one's version. {dir, version: "" when unknown, newest}, or {}, also while GitHub can't be reached.
func update_of_found() -> Dictionary:
	var top := newest()
	var installs: Object = app.get("installs")
	if top.is_empty() or _answer == "no connection" or not (installs.call("current") as Dictionary).is_empty():
		return {}
	var dir := str(installs.call("found_elsewhere"))
	if dir == "":
		return {}
	var version := str(Installs.read(dir, false)["version"])
	if version != "unknown" and not Installs.newer(str(top["version"]), version):
		return {}
	return {"dir": dir, "version": "" if version == "unknown" else version, "newest": top}


## The one answer to "is there a newer Zenith?": newest() when it is newer than the version in use, whether or not it is
## installed already. {} otherwise, when none is installed, and while GitHub can't be reached.
func update() -> Dictionary:
	var top := newest()
	var now: Dictionary = (app.get("installs") as Object).call("current")
	if top.is_empty() or now.is_empty() or _answer == "no connection" or not Installs.newer(str(top["version"]), str(now["version"])):
		return {}
	return top


## The folder update() is installed in already, or "": then there is nothing to download, only to switch to.
func update_dir() -> String:
	var top := update()
	if top.is_empty():
		return ""
	for i: Dictionary in (app.get("installs") as Object).call("list"):
		if str(i["version"]) == str(top["version"]):
			return str(i["dir"])
	return ""


## Whether update() may still catch the eye: the player hasn't pressed "Not now" or seen the Versions page for it, nor
## for a newer one.
func unnoticed() -> bool:
	var top := update()
	var seen := str((app.get("config") as Object).call("get_value", "versions", "noticed"))
	return not top.is_empty() and (seen == "" or Installs.newer(str(top["version"]), seen))


## They have seen it: it stays marked, without the glow.
func notice() -> void:
	if unnoticed():
		(app.get("config") as Object).call("set_value", "versions", "noticed", str(update()["version"]))
		changed.emit()


## "You play 0.3.3. 0.3.4 is newer.", or "".
func newer_words() -> String:
	var top := update()
	return "" if top.is_empty() else "You play %s. %s is newer." % [str((app.get("installs") as Object).call("current")["version"]), str(top["version"])]


static func _is(d: Dictionary, key: String) -> bool:
	return d.get(key) is bool and d[key]


## The newest finished launcher in GitHub's answer about its own repository, whose releases are at `page`.
static func parse_launcher(data: Variant, platform: String, page := LAUNCHER_PAGE) -> Dictionary:
	var out := {}
	var tag := RegEx.create_from_string("^v(\\d{1,6}\\.\\d{1,6}\\.\\d{1,6})$")
	for r: Variant in data if data is Array else []:
		if not r is Dictionary or _is(r, "draft") or _is(r, "prerelease"):
			continue
		var m := tag.search(str(r.get("tag_name", "")))
		if m == null or not str(r.get("html_url", "")).begins_with(page):
			continue
		var version := m.get_string(1)
		var file := "Zenith-Launcher-%s-%s.zip" % [version, platform]
		var assets: Variant = r.get("assets", [])
		var mine: Array = (assets as Array).filter(func(a: Variant) -> bool: return a is Dictionary and str(a.get("name", "")) == file) if assets is Array else []
		if mine.is_empty():
			continue  # not for this system
		if out.is_empty() or Installs.newer(version, str(out["version"])):
			var asset := _asset(mine[0])
			if str(asset["url"]) != page + "download/v" + version + "/" + file or not is_sum(str(asset["sha256"])) or int(asset["size"]) <= 0:
				asset = {}
			out = {"version": version, "url": str(r["html_url"]), "notes": str(r.get("body", "")) if r.get("body") != null else "", "asset": asset}
	return out


static func _asset(a: Dictionary) -> Dictionary:
	var digest := str(a.get("digest", ""))
	return {"name": str(a["name"]), "url": str(a.get("browser_download_url", "")), "size": int(a.get("size", 0)),
		"sha256": digest.trim_prefix("sha256:") if digest.begins_with("sha256:") else ""}


static func is_sum(text: String) -> bool:
	return text.length() == 64 and text.is_valid_hex_number()


## GitHub's answer as our list. Drafts are left out, and tags that aren't a version's. A release of Zenith also carries the
## newest launcher's zips, "Zenith-Launcher-<its version>-<system>.zip": only the file with Zenith's own name counts.
static func parse(data: Variant, platform: String) -> Array:
	var out: Array = []
	if not data is Array:
		return out
	var tag := RegEx.create_from_string("^v\\d+(\\.\\d+)*(-[0-9A-Za-z.]+)?$")
	for r: Variant in data:
		if not r is Dictionary:
			continue
		var d: Dictionary = r
		if _is(d, "draft") or tag.search(str(d.get("tag_name", ""))) == null:
			continue
		var version := str(d["tag_name"]).trim_prefix("v")
		var asset := {}
		var assets: Variant = d.get("assets", [])
		if assets is Array:
			for a: Variant in assets:
				if a is Dictionary and str((a as Dictionary).get("name", "")) == "Zenith-%s-%s.zip" % [version, platform]:
					asset = _asset(a)
		var title := str(d.get("name", "")) if d.get("name") != null else ""
		var published := str(d.get("published_at", "")) if d.get("published_at") != null else ""
		out.append({"version": version, "title": title if title != "" else "Zenith " + version,
			"notes": str(d.get("body", "")) if d.get("body") != null else "", "url": str(d.get("html_url", "")),
			"published": int(Time.get_unix_time_from_datetime_string(published.trim_suffix("Z"))) if published != "" else 0,
			"prerelease": _is(d, "prerelease"), "asset": asset})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return Installs.newer(str(a["version"]), str(b["version"])))
	return out


# --- installing ----------------------------------------------------------------------------------------------------

func installing() -> bool:
	return step != ""


## What closing the launcher now would cut short, as a sentence for the player, or "".
func under_way() -> String:
	if step == "Downloading":
		return "Zenith is still being downloaded. The download stops, and installing it again goes on from there."
	return "Zenith is still being installed. The install stops and starts over next time, without downloading it again." if installing() else ""


func forget_error() -> void:
	error = ""
	changed.emit()


## Awaited; "" when the release is installed and chosen.
func install(release: Dictionary) -> String:
	if installing():
		return "Another version is being installed. Wait until it is done."
	if Installs.files_held() or bool((app.get("installs") as Object).call("removing")):
		error = Installs.FILLING if Installs.files_held() else Installs.REMOVING
		changed.emit()
		return error
	error = ""
	_step("Downloading")
	error = await _install(release)
	step = ""
	changed.emit()
	if error == "" and app.has_method("toast"):
		var tip: String = await (load("res://scripts/core/dlss.gd") as GDScript).call("tip", app, str((app.get("installs") as Object).call("current").get("dir", "")))
		if tip != "":
			app.call("toast", tip, "warn")
	return error


func _step(text: String) -> void:
	step = text
	changed.emit()


func _install(release: Dictionary) -> String:
	var installs: Object = app.get("installs")
	var version := str(release.get("version", ""))
	var asset: Dictionary = release.get("asset", {})
	if version == "" or not version.is_valid_filename():
		return "This release has no usable version number."
	if asset.is_empty():
		return "Zenith %s has no download for this system." % version
	if str(asset["sha256"]).length() != 64:
		return "Zenith %s has no SHA-256 to check the download with, so the launcher doesn't install it." % version
	var library := str((app.get("config") as Object).call("library_dir"))
	var target := library.path_join(version)
	if not Installs.read(target, true).is_empty():
		installs.call("select", target)
		return ""
	if DirAccess.dir_exists_absolute(target):
		return "%s is in the way: it is there, but Zenith isn't in it. Move or rename that folder and try again." % target
	if DirAccess.make_dir_recursive_absolute(library) != OK:
		return "The library folder %s can't be written to. Choose another one under Versions." % library

	await Installs.on_worker(delete_partials.bind(library))  # of installs that never ended; they take room

	var size := int(asset["size"])
	var zip := Paths.cache_dir().path_join("downloads").path_join(str(asset["name"]).get_file())
	delete_parts(zip)
	DirAccess.make_dir_recursive_absolute(zip.get_base_dir())
	var there := 0  # of a download kept from before: it takes its room already
	for kept: String in [zip, zip + ".part"]:
		if FileAccess.file_exists(kept) and FileAccess.get_size(kept) <= size:
			there = maxi(there, FileAccess.get_size(kept))
	var no_room := room_problem(zip.get_base_dir(), library, size, there)
	if no_room != "":
		return no_room
	if not await _have(zip, size, str(asset["sha256"])):
		var net: Object = app.get("net")
		var mine: Net.Job = net.call("download", str(asset["url"]), zip, size, str(asset["sha256"]), "Zenith " + version)
		job = mine
		changed.emit()
		if mine.active():
			await mine.finished
		job = null
		if mine.state == "cancelled":
			return STOPPED
		if mine.state != "done":
			return "Zenith %s wasn't downloaded: %s." % [version, mine.error]

	_step("Unpacking")
	var was := str((installs.call("current") as Dictionary).get("dir", ""))
	# None in the list, but one that ran before was found (and offered on Play): what the player put into its folder comes along just so.
	var found := str(installs.call("found_elsewhere")) if was == "" else ""
	var brought: Array = []
	var gone := left_out()
	var keep := look_in_use()
	var partial := library.path_join(PARTIAL + version)
	var why: String = await _unpack(zip, partial)
	if why == "":
		_step("Finishing")
		why = str(await Installs.on_worker(finish.bind(partial, target, was if found == "" else found, gone, keep, brought)))
	await Installs.on_worker(delete_partial.bind(partial))
	if why != "":
		return why
	DirAccess.remove_absolute(zip)
	installs.call("select", target)
	if found != "" and not brought.is_empty() and app.has_method("toast"):
		app.call("toast", "Copied from %s: %s%s." % [found, ", ".join(brought.slice(0, 5)), " and %d more" % (brought.size() - 5) if brought.size() > 5 else ""], "good")
	return ""


## Why there isn't room to download and unpack `size` bytes, `there` of which are downloaded already, or "". A version unpacked
## is a little over its zip.
static func room_problem(cache: String, library: String, size: int, there := 0) -> String:
	var needs := {cache: size - there, library: size * 3 / 2}
	if same_disk(cache, library, _free(cache), _free(library)):
		needs = {library: size * 5 / 2 - there}
	for dir: String in needs:
		var free := _free(dir)
		if free > 0 and free < int(needs[dir]):
			return "There isn't enough room on the disk of %s: %.1f GB is needed and %.1f GB is free. Make room, or choose another library folder under Versions." % [
				dir, int(needs[dir]) / 1073741824.0, free / 1073741824.0]
	return ""


static func _free(dir: String) -> int:
	var d := DirAccess.open(dir)
	return d.get_space_left() if d != null else 0


## Whether two folders are on the same disk, as far as can be told: on Windows by the drive's letter. Elsewhere a disk can
## be anywhere in the tree, and two folders with the same room left are on one.
static func same_disk(a: String, b: String, free_a: int, free_b: int, system := OS.get_name()) -> bool:
	return a.left(2).to_lower() == b.left(2).to_lower() if system == "Windows" else absi(free_a - free_b) < 16 * 1024 * 1024


## The whole download is there from before (unpacking failed, or the launcher was closed).
func _have(zip: String, size: int, sha256: String) -> bool:
	if not FileAccess.file_exists(zip) or (size > 0 and FileAccess.get_size(zip) != size):
		return false
	var hash_of := func() -> String: return FileAccess.get_sha256(zip)
	return str(await Installs.on_worker(hash_of)).to_lower() == sha256.to_lower()


func _unpack(zip: String, partial: String) -> String:
	var why := str(await Installs.on_worker(_prepare.bind(zip, partial)))
	if why != "":
		return why
	var tool := unpacker(zip, partial)
	if not tool.is_empty():
		var pid := OS.create_process(str(tool[0]), tool[1])
		if pid > 0:
			var tree := Engine.get_main_loop() as SceneTree
			while OS.is_process_running(pid):
				await tree.create_timer(0.1).timeout
			if OS.get_process_exit_code(pid) == 0 and bool(await Installs.on_worker(is_whole.bind(zip, partial))):
				await Installs.on_worker(give_rights.bind(partial))
				return ""
			await Installs.on_worker(delete_partial.bind(partial))  # tried again below, from nothing
	return str(await Installs.on_worker(unpack_here.bind(zip, partial)))


## Whether every file of the zip is there in its size.
static func is_whole(zip: String, partial: String) -> bool:
	var sizes: Dictionary = (load("res://scripts/core/model_catalog.gd") as GDScript).call("zip_sizes", zip)
	for name: String in sizes:
		var file := partial.path_join(name)
		if not name.ends_with("/") and (not FileAccess.file_exists(file) or FileAccess.get_size(file) != int(sizes[name])):
			return false
	return true


## [a program that unpacks zips, its arguments], or [] without one: then Godot's own reader does it, which holds each file
## in memory whole. Windows' tar and bsdtar stream a file of nearly 1 GB, and so does unzip.
static func unpacker(zip: String, partial: String, system := OS.get_name(), path := OS.get_environment("PATH")) -> Array:
	if system == "Windows":
		var tar := OS.get_environment("SystemRoot").path_join("System32/tar.exe")
		return [tar, ["-xf", zip, "-C", partial]] if FileAccess.file_exists(tar) else []
	for tool: Array in [["unzip", ["-q", "-o", zip, "-d", partial]], ["bsdtar", ["-xf", zip, "-C", partial]]]:
		for dir in path.split(":", false):
			if FileAccess.file_exists(dir.path_join(tool[0])):
				return [dir.path_join(tool[0]), tool[1]]
	return []


## On Linux: every program and script of a version may be run again, whatever unpacked it, and nobody but its owner may
## change any of it. A zip made on Windows, and Godot's reader, say nothing about the one and "everybody" for the other.
## Nothing is done elsewhere.
static func give_rights(dir: String) -> void:
	if OS.get_name() == "Windows":
		return
	var folder := DirAccess.open(dir)
	if folder == null:
		return
	folder.include_hidden = true
	_set_rights(dir, false)
	for f in folder.get_files():
		_set_rights(dir.path_join(f), is_program(dir.path_join(f)))
	for sub in folder.get_directories():
		if not folder.is_link(sub):  # (what it leads to isn't ours)
			give_rights(dir.path_join(sub))


static func _set_rights(path: String, program: bool) -> void:
	var has := int(FileAccess.get_unix_permissions(path))
	if has != 0 and rights(has, program) != has:
		FileAccess.set_unix_permissions(path, rights(has, program))


## `has` without the right to write for group and others; who may read a program may run it.
static func rights(has: int, program: bool) -> int:
	return (has | (has >> 2 & 0x49 if program else 0)) & ~0x12


## A Linux program or a script by how it begins, but not a library.
static func is_program(file: String) -> bool:
	var f := FileAccess.open(file, FileAccess.READ)
	if f == null or file.get_extension() == "so":
		return false
	var begins := f.get_buffer(4)
	return begins.size() == 4 and (begins.decode_u32(0) == 0x464c457f or begins.decode_u16(0) == 0x2123)  # "\x7fELF", "#!"


static func _prepare(zip: String, partial: String) -> String:
	var why := zip_problem(zip)
	if why != "":
		DirAccess.remove_absolute(zip)
		return why
	delete_partial(partial)
	if DirAccess.make_dir_recursive_absolute(partial) != OK:
		return "%s can't be written to. Choose another library folder under Versions." % partial.get_base_dir()
	return ""


## Why a zip isn't unpacked, or "".
static func zip_problem(zip: String) -> String:
	var reader := ZIPReader.new()
	if reader.open(zip) != OK:
		return "The download isn't a zip that can be read, so it was deleted. Try again."
	var names := reader.get_files()
	reader.close()
	var has_program := false
	for name in names:
		if not name_ok(name):
			return "The download has a file that would land outside its folder (%s), so it was deleted and nothing was installed." % name.left(80)
		has_program = has_program or name.get_file() == Paths.program_name().get_file()
	return "" if has_program else "The download has no %s in it, so it was deleted." % Paths.program_name().get_file()


## False for a name in a zip that could be written outside the folder it is unpacked in.
static func name_ok(name: String) -> bool:
	if name == "" or name.begins_with("/") or name.contains("\\") or name.contains(":"):
		return false
	return not name.split("/").has("..")


## Unpacks with Godot's own reader, on a worker thread.
static func unpack_here(zip: String, partial: String) -> String:
	DirAccess.make_dir_recursive_absolute(partial)
	var reader := ZIPReader.new()
	if reader.open(zip) != OK:
		return "The download couldn't be unpacked. Try again."
	var sizes: Dictionary = (load("res://scripts/core/model_catalog.gd") as GDScript).call("zip_sizes", zip)
	for name in reader.get_files():
		var to := partial.path_join(name)
		if name.ends_with("/"):
			DirAccess.make_dir_recursive_absolute(to)
			continue
		DirAccess.make_dir_recursive_absolute(to.get_base_dir())
		var f := FileAccess.open(to, FileAccess.WRITE)
		if f == null:
			reader.close()
			return "%s couldn't be written. Check that the disk has room and try again." % to
		var data := reader.read_file(name)
		if data.size() != int(sizes.get(name, 0)):  # it is empty when it couldn't be read
			reader.close()
			return "%s couldn't be read from the download: it needs %s of free memory. Close other programs and try again." % [name.get_file(), String.humanize_size(int(sizes.get(name, 0)))]
		var ok := f.store_buffer(data)
		f.close()
		if Paths.disk.is_valid():
			Paths.disk.call(to)
		if not ok or FileAccess.get_size(to) != data.size():  # Paths.write_file() says why it is looked at again
			reader.close()
			return "%s couldn't be written. Check that the disk has room and try again." % to
	reader.close()
	give_rights(partial)
	return ""


## The unpacked files become the version's folder, with what the player had added to the one in use before.
static func finish(partial: String, target: String, was: String, gone: Array = [], keep := "", brought: Array = []) -> String:
	var from := partial
	if not FileAccess.file_exists(from.path_join(Paths.program_name())):
		for sub in DirAccess.get_directories_at(partial):  # the zip has one folder at its top
			if FileAccess.file_exists(partial.path_join(sub).path_join(Paths.program_name())):
				from = partial.path_join(sub)
	if not FileAccess.file_exists(from.path_join(Paths.program_name())):
		return "The download was unpacked, but %s isn't in it. Nothing was changed." % Paths.program_name().get_file()
	if OS.get_name() != "macOS" and Installs.has_link(from):
		return "The download has a link in it, which Zenith's never have. Nothing was changed."
	_drop(from.path_join("addons"), gone)
	if was != "":
		var why := carry_over(was, from, keep, brought)
		if why != "":
			return why
	if not Paths.write_file(from.path_join(Installs.MARKER), "The Zenith launcher installed this version and may remove it. Delete this file and it won't.\n".to_utf8_buffer()):
		return "The new version's folder can't be written to. Check that the disk has room and try again."
	if DirAccess.rename_absolute(from, target) != OK:
		return "The new version couldn't be put in %s. A virus scanner may still be reading it; try again in a minute." % target
	return ""


## The add-ons the player uninstalled (addons.gd), which a new version is installed without.
func left_out() -> Array:
	var kept: Variant = (app.get("config") as Object).call("get_value", "addons", "uninstalled")
	return (kept as Array).duplicate() if kept is Array else []


## Takes those out of an unpacked download: "<id>_<version>.zip" and folders <id>.
static func _drop(dir: String, gone: Array) -> void:
	if not DirAccess.dir_exists_absolute(dir):
		return
	for f in DirAccess.get_files_at(dir):
		var cut := f.get_basename().rfind("_")
		if f.to_lower().ends_with(".zip") and cut > 0 and gone.has(f.left(cut)):
			DirAccess.remove_absolute(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		if gone.has(d):
			_delete_tree(dir.path_join(d))


## The look in use that left the download: its add-on comes along to the new version.
func look_in_use() -> String:
	return str((load("res://scripts/core/addons.gd") as GDScript).call("look_in_use", app.get("zenith")))  # not at the launcher's start


## Copies what the player added to `was` into the new version `to`: NVIDIA's files for DLSS, and the model packs and
## add-ons the download doesn't have. Copies, so the old version still works. `brought` gets their names.
static func carry_over(was: String, to: String, keep := "", brought: Array = []) -> String:
	const FULL := "%s couldn't be copied to the new version. Check that the disk has room and try again."
	var ours := _dlss_ours(was.path_join(DLSS))
	for f: String in DLSS_FILES:
		var from := was.path_join(DLSS).path_join(f)
		var into := to.path_join(DLSS).path_join(f)
		if ours.has(f) or not FileAccess.file_exists(from) or FileAccess.file_exists(into):
			continue
		DirAccess.make_dir_recursive_absolute(into.get_base_dir())
		if not Paths.copy_file(from, into):
			return FULL % f
		brought.append(f)
	var failed := _bring(was.path_join("models"), to.path_join("models"), [], brought)
	if failed == "":
		# What only came with the old download stays behind, but not `keep`: nobody's picture changes under them.
		var bundled := _bundled(was).filter(func(id: Variant) -> bool: return str(id) != keep) + _bundled(to)
		failed = _bring(was.path_join("addons"), to.path_join("addons"), bundled, brought)
	return FULL % failed if failed != "" else ""


## The names in the list of DLSS's files that came with a Zenith: a line for each, "<SHA-256>  <name>".
static func _dlss_ours(dir: String) -> Array:
	var file := dir.path_join(DLSS_OURS)
	var out: Array = []
	if FileAccess.file_exists(file):
		for line in FileAccess.get_file_as_string(file).replace("\r", "").split("\n", false):
			if not line.begins_with("#"):
				out.append(line.get_slice("  ", 1).strip_edges().to_lower())
	return out


## The ids of the add-ons a download came with (addons/bundled.json, {id: on?}).
static func _bundled(version_dir: String) -> Array:
	var file := version_dir.path_join("addons/bundled.json")
	if not FileAccess.file_exists(file):
		return []
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(file)) != OK or not json.data is Dictionary:
		return []
	return (json.data as Dictionary).keys()


## Copies what is in folder `from` and not in `to`, but not the add-ons `bundled`: "<id>_<version>.zip" or a folder
## <id>, which the new download has its own of. The name of what couldn't be copied, or "".
static func _bring(from: String, to: String, bundled: Array, brought: Array) -> String:
	if not DirAccess.dir_exists_absolute(from):
		return ""
	DirAccess.make_dir_recursive_absolute(to)
	for f in DirAccess.get_files_at(from):
		var theirs := f == "bundled.json" or f.to_lower() in OLD_DOWNLOAD_PACKS and from.get_file() == "models" or bundled.any(func(id: Variant) -> bool: return f.begins_with(str(id) + "_") and f.ends_with(".zip"))
		if theirs or FileAccess.file_exists(to.path_join(f)):
			continue
		if not Paths.copy_file(from.path_join(f), to.path_join(f)):
			return f
		brought.append(f)
	for d in DirAccess.get_directories_at(from):
		if bundled.has(d) or DirAccess.dir_exists_absolute(to.path_join(d)):
			continue
		if not _copy_folder(from.path_join(d), to.path_join(d)):
			return d
		brought.append(d)
	return ""


static func _copy_folder(from: String, to: String) -> bool:
	var dir := DirAccess.open(from)
	if dir == null or DirAccess.make_dir_recursive_absolute(to) != OK:
		return false
	for f in dir.get_files():
		if not Paths.copy_file(from.path_join(f), to.path_join(f)):
			return false
	for sub in dir.get_directories():
		if not dir.is_link(from.path_join(sub)) and not _copy_folder(from.path_join(sub), to.path_join(sub)):
			return false
	return true


static func delete_partials(library: String) -> void:
	var folder := DirAccess.open(library)
	if folder == null:
		return
	folder.include_hidden = true  # to Linux, a name that begins with a dot is hidden
	for d in folder.get_directories():
		delete_partial(library.path_join(d))


## Deletes the unfinished downloads of other versions than `zip`, which nobody would go on with, by the names net.gd gives
## them (.piece: older launchers). Add-ons are downloaded there too, some perhaps just now: theirs stay.
static func delete_parts(zip: String) -> void:
	var folder := DirAccess.open(zip.get_base_dir())
	if folder == null:
		return
	var ours := RegEx.create_from_string("^(Zenith-\\d[\\d.]*-[a-z0-9-]+\\.zip)\\.part(\\.txt|\\.piece)?$")
	for f in folder.get_files():
		var m := ours.search(f)
		if m != null and (m.get_string(1) != zip.get_file() or f.ends_with(".piece")) and not folder.is_link(f):
			folder.remove(f)


## Deletes an unfinished install of ours, and nothing else: only a folder named .partial-<version>.
static func delete_partial(partial: String) -> void:
	var name := partial.get_file()
	var version := name.trim_prefix(PARTIAL)  # a player's own .partial-backup stays
	if version == name or not version.left(1).is_valid_int() or not version.contains(".") or not DirAccess.dir_exists_absolute(partial):
		return
	if DirAccess.open(partial.get_base_dir()).is_link(partial):
		DirAccess.remove_absolute(partial)
	else:
		_delete_tree(partial)


## A link in it is taken away itself; what it points to is left alone.
static func _delete_tree(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.include_hidden = true
	for f in dir.get_files():
		DirAccess.remove_absolute(path.path_join(f))
	for sub in dir.get_directories():
		var full := path.path_join(sub)
		if dir.is_link(full):
			DirAccess.remove_absolute(full)
		else:
			_delete_tree(full)
	dir = null
	DirAccess.remove_absolute(path)
