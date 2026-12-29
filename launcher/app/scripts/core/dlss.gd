extends RefCounted
## NVIDIA's files for DLSS in a version of Zenith: which are there, putting in those of the zip the player downloaded from NVIDIA,
## taking them out again. Windows x64 only. The launcher never downloads that zip: the player's browser does, from NVIDIA, and only
## the zip the player then picks is read. DLSS is turned on and off in Zenith's own settings file, on only by the player's own
## answer to the question about NVIDIA's updater (ui/dlss_view.gd).
##
## One release of NVIDIA's fits Zenith's own part of DLSS (tools/dlss/README.md), so its zip and each file are known by their
## SHA-256 here, and nothing else is put in. Zenith asks Windows about NVIDIA's signature before it loads them.

const Bin := preload("res://scripts/core/bin.gd")
const Content := preload("res://scripts/core/content.gd")
const Installs := preload("res://scripts/core/installs.gd")
const Paths := preload("res://scripts/core/paths.gd")
const ZenithSettings := preload("res://scripts/core/zenith_settings.gd")

const RELEASE := "2.14.16"
const ZIP := "streamline-sdk-v%s.zip" % RELEASE
const DOWNLOAD := "https://github.com/NVIDIA-RTX/Streamline/releases/download/v%s/%s" % [RELEASE, ZIP]
const LICENSE_PAGE := "https://github.com/NVIDIA/DLSS/blob/v310.9.16/LICENSE.txt"  # the same text as LICENSE in the zip
const INSIDE := "bin/x64/"  # where they are in the zip
const DLSS := "nvngx_dlss.dll"
const LICENSE := "nvngx_dlss.license.txt"
const FOLDER := "vendor/nvidia"
const CONNECTS := "sl.interposer.dll"  # Zenith's own part
const MANIFEST := "zenith-sl-manifest.txt"  # Zenith's own files there with their SHA-256: 0.3.2 and 0.3.3 had three, later ones one
const ENDING := ".new"
const CLOSE_FIRST := "Zenith is running or starting. Close it first, then press the button again."
const YOURS := ".yours"  # after the name of a player's own DLSS file for which there is no recycle bin; Zenith loads none so called

const WANTED := "It has to be %s from NVIDIA, 276 MB. Press Get DLSS for it, wait until your browser is done, then press Find again." % ZIP
const CANT := "This download of Zenith can't use DLSS: %s. Another version, from the Downloads list on the Versions page, may."

## Tests put their own in.
static var zip_size := 276016170
static var zip_sum := "32041e51db0cab709a271b72a352281b690c2abbd669a827809401a5dd23956b"
static var sums := {
	"sl.common.dll": "38eea3b4209afc455636ea372b5933d65fcc13becec6c84d101dcfc4d8648f75",
	"sl.dlss.dll": "18871eea87c90345da97d8109faa81ea7d5840e8d99b51b55b0e46cfa177f84e",
	DLSS: "d00b5b0ab29c3ca101b70c3a5ecb3a01b7ef33766a3383a28a18623083e6123e",
	LICENSE: "3027f23ca5a46dd9cb8183fbd522983a86f64d7daac5982912bf9f214671f294",
}
static var system := ""  # "yes" or "no" instead of whether this is Windows x64
static var card := ""  # instead of the graphics card the launcher runs on

## Where the last take() or copy() left the player's own nvngx_dlss.dll that it replaced, as a sentence, or "".
static var kept := ""

static var _seen := {}  # a version's folder -> [what its files were like, look()]


static func possible() -> bool:
	return system == "yes" if system != "" else OS.get_name() == "Windows" and Engine.get_architecture_name() == "x86_64"


static func place(dir: String, name: String) -> String:
	return dir.path_join(FOLDER).path_join(name)


## The graphics card the launcher runs on; a laptop may have another one as well.
static func card_name() -> String:
	return card if card != "" else RenderingServer.get_video_adapter_name()


static func is_rtx(name: String) -> bool:
	return RegEx.create_from_string("(?i)\\bRTX\\b").search(name) != null


# --- what is there -------------------------------------------------------------------------------------------------

## look() of a version, awaited, and kept until a file changes.
static func state(dir: String) -> Dictionary:
	while Installs.files_held():  # a file that is being read can't be replaced
		await (Engine.get_main_loop() as SceneTree).process_frame
	var mark := _mark(dir)
	if not _seen.has(dir) or str(_seen[dir][0]) != mark:
		_seen[dir] = [mark, await Installs.on_worker(look.bind(dir))]
	return _seen[dir][1]


static func _mark(dir: String) -> String:
	var out := PackedStringArray()
	for name: String in [CONNECTS, MANIFEST] + sums.keys():
		var file := place(dir, name)
		out.append("%d %d" % [FileAccess.get_size(file), FileAccess.get_modified_time(file)] if FileAccess.file_exists(file) else "-")
	return ",".join(out)


## {cant: why this version can't use DLSS whatever is added, needs: NVIDIA's files it needs, missing: those not there,
## wrong: those there that Zenith won't take, other: NVIDIA's DLSS of another release is there, which Zenith judges itself}
static func look(dir: String) -> Dictionary:
	var own := _own(dir)
	var out := {"cant": _cant(dir, own), "needs": [], "missing": [], "wrong": [], "other": false}
	if out["cant"] != "":
		return out
	out["needs"] = needs(own)
	for name: String in out["needs"]:
		if not FileAccess.file_exists(place(dir, name)):
			out["missing"].append(name)
		elif FileAccess.get_sha256(place(dir, name)) != str(sums[name]):
			if name == DLSS:
				out["other"] = true
			else:
				out["wrong"].append(name)
	return out


static func whole(state: Dictionary) -> bool:
	return str(state["cant"]) == "" and (state["missing"] as Array).is_empty() and (state["wrong"] as Array).is_empty()


## NVIDIA's files a version needs with `own` files of Zenith's: 0.3.2 and 0.3.3 only one, the others were Zenith's own.
static func needs(own: Dictionary) -> Array:
	return sums.keys().filter(func(name: String) -> bool: return name != LICENSE and not own.has(name))


## Zenith's own files there: {name: its SHA-256 as the download has it}.
static func _own(dir: String) -> Dictionary:
	var out := {}
	var file := place(dir, MANIFEST)
	if FileAccess.file_exists(file) and FileAccess.get_size(file) < 65536:
		for line in FileAccess.get_file_as_string(file).replace("\r", "").split("\n", false):
			if line.length() > 66 and line[64] == " ":
				out[line.substr(65).lstrip(" *").to_lower()] = line.left(64).to_lower()
	return out


static func _cant(dir: String, own: Dictionary) -> String:
	if not own.has(CONNECTS):
		return CANT % "it came without Zenith's own files for it"
	for name: String in own:
		if name != name.get_file() or not FileAccess.file_exists(place(dir, name)) or FileAccess.get_sha256(place(dir, name)) != str(own[name]):
			return CANT % ("Zenith's own %s isn't the one it came with" % name.get_file())
	return ""


## The player's other versions that have all that the version in `dir` needs, newest first; `all` is installs.list(). Awaited.
static func others(all: Array, dir: String) -> Array:
	var wanted: Array = (await state(dir))["needs"]
	var out: Array = []
	for i: Dictionary in all:
		if wanted.is_empty() or Installs.same_path(str(i["dir"]), dir):
			continue
		var there := await state(str(i["dir"]))
		if whole(there) and not bool(there["other"]) and wanted.all(func(n: String) -> bool: return (there["needs"] as Array).has(n)):
			out.append(i)
	return out


# --- putting them in and taking them out ---------------------------------------------------------------------------

## Puts NVIDIA's files out of the player's `zip` into the version in `dir`, all or none; "" or why not. The zip is only read.
## On a worker, as copy() and remove().
static func take(dir: String, zip: String) -> String:
	if not FileAccess.file_exists(zip):
		return "%s isn't there any more. %s" % [zip.get_file(), WANTED]
	if FileAccess.get_size(zip) < zip_size and zip.get_file().to_lower().begins_with("streamline-sdk-v" + RELEASE):
		return "%s isn't whole: %s of %s are there. %s" % [zip.get_file(), _mb(FileAccess.get_size(zip)), _mb(zip_size), WANTED]
	if FileAccess.get_size(zip) != zip_size or FileAccess.get_sha256(zip) != zip_sum:
		return "%s isn't the zip that Zenith needs, or it is damaged. %s" % [zip.get_file(), WANTED]
	var reader := ZIPReader.new()
	if reader.open(zip) != OK:
		return "%s can't be read. Is it open in another program?" % zip.get_file()
	var why := _put(dir, func(name: String, to: String) -> bool:
		return Paths.write_file(to, reader.read_file(INSIDE + name), ".part"))
	reader.close()
	return why


static func _mb(bytes: int) -> String:
	return "%d MB" % (bytes / 1000000)


## The same from another version that has them.
static func copy(dir: String, from: String) -> String:
	return _put(dir, func(name: String, to: String) -> bool: return Paths.copy_file(place(from, name), to))


## `get_one`(name, to) writes one of NVIDIA's files. First all of them beside their places, then they get their names.
static func _put(dir: String, get_one: Callable) -> String:
	kept = ""
	var own := _own(dir)
	var why := _cant(dir, own)
	if why != "":
		return why
	why = _link(dir)
	if why != "":
		return why
	var names := needs(own) + [LICENSE]
	for name: String in names:
		if not bool(get_one.call(name, place(dir, name) + ENDING)) or FileAccess.get_sha256(place(dir, name) + ENDING) != str(sums[name]):
			why = "%s couldn't be put into %s. Nothing was changed. Check that the disk has room and that you may write there." % [name, dir.path_join(FOLDER)]
			break
	var before := {}  # name -> what was there, to go back to
	var beside := ""
	if why == "":
		for name: String in names:
			var target := place(dir, name)
			var there := FileAccess.file_exists(target)
			if there and FileAccess.get_sha256(target) == str(sums[name]):
				continue  # it is the one already
			before[name] = FileAccess.get_file_as_bytes(target) if there else null
			if there and name == DLSS:
				beside = _keep(target)
			if there and name == DLSS and kept == "":
				why = "Your own %s couldn't be kept, so it wasn't replaced." % name
			elif not Paths.replace_file(target + ENDING, target):
				why = "%s couldn't be put into %s." % [name, dir.path_join(FOLDER)]
			if why != "":
				why += _put_back(dir, before)
				if beside != "" and FileAccess.file_exists(target) and FileAccess.get_file_as_bytes(target) == before[name]:
					DirAccess.remove_absolute(beside)
					kept = ""
				break
	for name: String in names:
		if FileAccess.file_exists(place(dir, name) + ENDING):
			DirAccess.remove_absolute(place(dir, name) + ENDING)
	return why


## Moves the player's own file to the recycle bin, or gives it another name beside where there is none; says so in `kept`, which
## stays "" when neither can be done. The path of the one beside, or "".
static func _keep(target: String) -> String:
	var bytes := FileAccess.get_file_as_bytes(target)
	if Bin.put(target) == "" and not FileAccess.file_exists(target):
		kept = "Your own %s is in the recycle bin." % target.get_file()
		return ""
	var beside := target + YOURS
	var n := 1
	while FileAccess.file_exists(beside) or DirAccess.dir_exists_absolute(beside):
		n += 1
		beside = target + YOURS + str(n)
	if bytes.is_empty() or not Paths.write_file(beside, bytes):
		return ""
	kept = "Your own %s is still there, now called %s." % [target.get_file(), beside.get_file()]
	return beside


## Makes the files in `before` what they were, and says whether that was possible.
static func _put_back(dir: String, before: Dictionary) -> String:
	var gone := PackedStringArray()
	var changed := false
	for name: String in before:
		var target := place(dir, name)
		if before[name] == null:
			if FileAccess.file_exists(target):
				DirAccess.remove_absolute(target)
				changed = changed or FileAccess.file_exists(target)
		elif not FileAccess.file_exists(target) or FileAccess.get_file_as_bytes(target) != before[name]:
			if not Paths.write_file(target, before[name]):
				if FileAccess.file_exists(target):
					changed = true
				else:
					gone.append(name)
	if gone.is_empty() and not changed:
		return " Nothing was changed. Close Zenith and try again."
	var now := "%s %s missing there now." % [" and ".join(gone), "is" if gone.size() == 1 else "are"] if not gone.is_empty() else "Some of the new files are in place already."
	return " Not everything could be put back: %s Close Zenith, check that the disk has room, then press Find again." % now


## A folder or file there that leads elsewhere is left alone.
static func _link(dir: String) -> String:
	var paths: Array = [dir.path_join("vendor"), dir.path_join(FOLDER)]
	for name: String in sums:
		paths.append(place(dir, name))
	for path: String in paths:
		var parent := DirAccess.open(path.get_base_dir())
		if parent == null or parent.is_link(path):
			return "%s is a link to another place, so the launcher leaves it alone." % path
	return ""


## Moves NVIDIA's files to the recycle bin, never Zenith's own; "" or why not.
static func remove(dir: String) -> String:
	var why := _link(dir)
	if why != "":
		return why
	for name: String in needs(_own(dir)) + [LICENSE]:
		if FileAccess.file_exists(place(dir, name)):
			why = Content.trash(place(dir, name))
			if why != "" or FileAccess.file_exists(place(dir, name)):
				return why if why != "" else "%s is still there. Close Zenith and try again." % name
	return ""


## Why nothing can be changed in a version just now, or "": Windows holds a file that runs, and an install copies it.
static func in_the_way(app: Object) -> String:
	if Installs.files_held():
		return Installs.FILLING
	var game: Object = app.get("game")
	if game != null and (bool(game.call("running")) or bool(game.get("preparing"))):
		return "Close Zenith first: it may be using the files."
	if bool((app.get("releases") as Object).call("installing")) or bool((app.get("installs") as Object).call("removing")):
		return "A version is being installed or removed. Wait until that is done."
	return ""


# --- on and off ----------------------------------------------------------------------------------------------------

## Whether Zenith draws with DLSS where it can: chosen, and the player's yes to NVIDIA's updater is there.
static func is_on(app: Object) -> bool:
	return _chosen(app) == "dlss" and _allowed(app)


## Whether Zenith's Automatic may pick DLSS (client upscalers.gd auto_pick): it does where the files, the card and the yes are there.
static func by_automatic(app: Object) -> bool:
	return _chosen(app) == "auto" and _allowed(app)


static func _chosen(app: Object) -> String:
	return str((app.get("zenith") as Object).call("get_value", "graphics", "upscaler", ""))


static func _allowed(app: Object) -> bool:
	return bool((app.get("zenith") as Object).call("get_value", "graphics", "dlss_consent", false))


## Only after the player's own yes: saves what Zenith's "Use DLSS" saves (client settings_window.gd _dlss_prompt_answer). "" or why not.
static func turn_on(app: Object) -> String:
	if _playing(app):
		return CLOSE_FIRST
	var zenith: Object = app.get("zenith")
	zenith.call("reload")
	var was := _chosen(app)
	if not bool(zenith.call("set_values", {"graphics/dlss_consent": true, "graphics/upscaler": "dlss"})):
		return ZenithSettings.not_saved(zenith)
	if was != "dlss":
		(app.get("config") as Object).call("set_value", "dlss", "before", was)
	return ""


## Takes the yes back, as Zenith's Withdraw does, and where DLSS is chosen, chooses the upscaler there was before. "" or why not.
static func turn_off(app: Object) -> String:
	if _playing(app):
		return CLOSE_FIRST
	var zenith: Object = app.get("zenith")
	zenith.call("reload")
	var values := {"graphics/dlss_consent": null}
	if _chosen(app) == "dlss":
		var was := str((app.get("config") as Object).call("get_value", "dlss", "before"))
		values["graphics/upscaler"] = was if was != "" else null
	if not bool(zenith.call("set_values", values)):
		return ZenithSettings.not_saved(zenith)
	(app.get("config") as Object).call("set_value", "dlss", "before", "")  # used once (main.gd _forget_upscaler)
	return ""


## After NVIDIA's files were taken out of the version in `dir`: DLSS off and the yes taken back, whatever is chosen, so that files
## put in later don't start it unasked; unless the version in use is another one that has them.
## What to say about it, or "". Awaited.
static func off_without(app: Object, dir: String) -> String:
	var used := str(((app.get("installs") as Object).call("current") as Dictionary).get("dir", ""))
	(app.get("zenith") as Object).call("reload")
	if _chosen(app) != "dlss" and not _allowed(app):
		return ""
	if used != "" and not Installs.same_path(used, dir) and whole(await state(used)):
		return ""
	var why := turn_off(app)
	return "DLSS is off." if why == "" else "DLSS is still allowed in Zenith's settings. " + why


static func _playing(app: Object) -> bool:
	var game: Object = app.get("game")
	return bool((app.get("zenith") as Object).get("locked")) or game != null and (bool(game.call("running")) or bool(game.get("preparing")))


## What in Zenith's settings keeps DLSS from drawing though it is on, or "".
static func hurdle(app: Object) -> String:
	var zenith: Object = app.get("zenith")
	if str(zenith.call("get_value", "graphics", "renderer", "")).to_lower() == "vulkan":
		return "Zenith's Renderer is Vulkan, and DLSS needs Direct3D 12. Change it in Zenith under Settings, Graphics."
	if float(zenith.call("get_value", "graphics", "render_scale", 0.8)) > 1.001:
		return "Game render scaling is above 100%, and DLSS only draws at 100% or less. Change it under Settings, Video."
	return ""


# --- telling once --------------------------------------------------------------------------------------------------

## After an install: what to tell a player who has an RTX card and not yet NVIDIA's files, once ever; else "". Awaited.
static func tip(app: Object, dir: String) -> String:
	var config: Object = app.get("config")
	if not possible() or not is_rtx(card_name()) or bool(config.call("get_value", "dlss", "told")):
		return ""
	var now := await state(dir)
	if str(now["cant"]) != "" or whole(now):
		return ""
	config.call("set_value", "dlss", "told", true)
	return "Your graphics card can use NVIDIA DLSS in Zenith. To add it: Settings, Get DLSS."
