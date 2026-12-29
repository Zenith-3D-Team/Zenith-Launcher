extends SceneTree
## NVIDIA's files for DLSS in a version of Zenith: which zip is taken and why another isn't, that all files are put in or none, and
## what the Settings and the Versions page say and do. With a made-up zip and its sums: nothing of NVIDIA's is here.
##   -s res://tests/dlss_test.gd -- --scratch=<dir> ... [--nvidia-zip=<NVIDIA's own zip on this computer>]
##   (launcher/tools/check.py gives the folders; without them nothing runs)

const Args := preload("res://scripts/core/args.gd")
const Bin := preload("res://scripts/core/bin.gd")
const Content := preload("res://scripts/core/content.gd")
const Dlss := preload("res://scripts/core/dlss.gd")
const DlssView := preload("res://scripts/ui/dlss_view.gd")
const Installs := preload("res://scripts/core/installs.gd")
const Paths := preload("res://scripts/core/paths.gd")
var main: Control
var library := ""
var work := ""
var zip := ""  # the made-up one
var opened: Array = []
var picks: Array = []  # what the system's window was asked for
var answer := ""  # the file the player chooses in it; "" closes it
var passed := 0
var failed := 0


func _initialize() -> void:
	_run()


func check(ok: bool, what: String, got: Variant = null) -> void:
	passed += int(ok)
	failed += int(not ok)
	print("%s  %s%s" % ["ok  " if ok else "FAIL", what, "" if ok or got == null else "  " + str(got)])


func _frames(n := 6) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	for option: String in ["--scratch=", "--config=", "--zenith-user-dir=", "--library-dir=", "--cache-dir="]:
		if Args.value(option) == "":  # else it would write into the player's own launcher
			print("FAIL  %s is needed" % option)
			quit(1)
			return
	work = Args.value("--scratch=").path_join("work")
	library = Args.value("--library-dir=")
	Content.trash_to = Args.value("--scratch=").path_join("bin")
	_words()
	var real := Args.value("--nvidia-zip=")
	if real != "":
		_real(real)
	Dlss.system = "yes"
	Dlss.card = "Some other card"
	DlssView.open_outside = func(url: String) -> void: opened.append(url)
	DlssView.pick = func(heading: String, start: String, then: Callable, filters: PackedStringArray) -> void:
		picks.append([heading, start, filters])
		if answer != "":
			then.call(answer)
	_made_up()
	_taken()
	_refused()
	_older()
	_connecting()
	_writing()
	_kept()
	_not_back()
	await _pages()
	print("%d passed, %d failed" % [passed, failed])
	main.queue_free()
	await _frames()
	quit(1 if failed > 0 else 0)


func _file(path: String, bytes: PackedByteArray) -> String:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()
	return path


func _zip(path: String, files: Dictionary) -> String:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var zip := ZIPPacker.new()
	zip.open(path)
	for name: String in files:
		zip.start_file(name)
		zip.write_file(files[name])
		zip.close_file()
	zip.close()
	return path


## A made-up version of Zenith with these of Zenith's own files; none: a download without them.
func _version(name: String, own: Array = [Dlss.CONNECTS]) -> String:
	var dir := library.path_join(name)
	_file(dir.path_join(Paths.program_name()), [1])
	_file(dir.path_join("BUILD.json"), JSON.stringify({"version": name}).to_utf8_buffer())
	_file(dir.path_join(Installs.MARKER), [1])
	if not own.is_empty():
		var list := "# made up\r\n"
		for file: String in own:
			list += "%s  %s\r\n" % [FileAccess.get_sha256(_file(Dlss.place(dir, file), file.to_utf8_buffer())), file]
		_file(Dlss.place(dir, Dlss.MANIFEST), list.to_utf8_buffer())
	return dir


func _listing(dir: String) -> Array:
	return Array(DirAccess.get_files_at(dir.path_join(Dlss.FOLDER)))


func _words() -> void:
	check(Dlss.DOWNLOAD == "https://github.com/NVIDIA-RTX/Streamline/releases/download/v2.14.16/streamline-sdk-v2.14.16.zip", "the zip comes from NVIDIA's own release", Dlss.DOWNLOAD)
	check(Dlss.sums.values().all(func(x: String) -> bool: return x.length() == 64 and x.is_valid_hex_number()) and Dlss.zip_sum.length() == 64, "every sum is a whole one")
	var guide := ProjectSettings.globalize_path("res://").path_join("../../docs/USER-GUIDE.md").simplify_path()
	if FileAccess.file_exists(guide):
		var text := FileAccess.get_file_as_string(guide)
		check(text.contains("/tag/v" + Dlss.RELEASE) and text.contains(Dlss.ZIP) and Dlss.needs({}).all(func(n: String) -> bool: return text.contains(n)), "release, zip and files are those of the Player's Guide")
	for c: Array in [["NVIDIA GeForce RTX 3060", true], ["NVIDIA RTX A2000", true], ["NVIDIA GeForce GTX 1070", false], ["AMD Radeon RX 7800", false], ["", false]]:
		check(Dlss.is_rtx(c[0]) == c[1], "an RTX card: " + str(c))
	# The launcher itself has no way to fetch it: the address is only ever given to the browser.
	var code := FileAccess.get_file_as_string("res://scripts/core/dlss.gd") + FileAccess.get_file_as_string("res://scripts/ui/dlss_view.gd")
	check(not code.contains("net.gd") and not code.contains("\"net\"") and not code.contains("app.net") and not code.contains("HTTP") and not code.contains("\"download\""), "nothing here downloads")


## NVIDIA's own zip, when somebody gives one: only read, and what came out of it is deleted.
func _real(real: String) -> void:
	var dir := _version("real")
	check(Dlss.take(dir, real) == "" and Dlss.whole(Dlss.look(dir)) and not bool(Dlss.look(dir)["other"]), "NVIDIA's own zip", Dlss.look(dir))
	check(_listing(dir).size() == 6, "three files of it, the licence, and Zenith's two", _listing(dir))
	_gone(dir)


func _bytes(name: String) -> PackedByteArray:
	return ("NVIDIA's " + name).repeat(100).to_utf8_buffer()


func _made_up() -> void:
	var files := {"readme.txt": PackedByteArray([1]), "bin/x64/development/nvngx_dlss.dll": PackedByteArray([2]), "nvngx_dlss.dll": PackedByteArray([3])}
	for name: String in Dlss.sums.keys():
		files[Dlss.INSIDE + name] = _bytes(name)
		Dlss.sums[name] = FileAccess.get_sha256(_file(work.path_join("sum"), _bytes(name)))
	zip = _zip(work.path_join(Dlss.ZIP), files)
	Dlss.zip_size = FileAccess.get_size(zip)
	Dlss.zip_sum = FileAccess.get_sha256(zip)


func _is_whole(dir: String) -> bool:
	return Dlss.sums.keys().all(func(n: String) -> bool: return FileAccess.file_exists(Dlss.place(dir, n)) and FileAccess.get_file_as_bytes(Dlss.place(dir, n)) == _bytes(n))


func _taken() -> void:
	var dir := _version("taken")
	var before := _listing(dir)
	check(Dlss.look(dir)["missing"] == Dlss.needs({}) and Dlss.needs({}).size() == 3, "three are missing", Dlss.look(dir))
	check(Dlss.take(dir, zip) == "" and _is_whole(dir) and Dlss.whole(Dlss.look(dir)), "all are put in", _listing(dir))
	check(_listing(dir).size() == before.size() + 4 and FileAccess.get_sha256(zip) == Dlss.zip_sum, "with the licence and nothing else; the zip stays as it is", _listing(dir))
	check(Dlss.take(dir, zip) == "" and _is_whole(dir), "and once more")
	for path: String in ["a folder/with (1) spaces & more's/my zip.zip", "Téléchargements/Ünï 日本語 Загрузки/zipé.zip"]:
		var odd := _version("odd")
		check(Dlss.take(odd, _file(work.path_join(path), FileAccess.get_file_as_bytes(zip))) == "" and _is_whole(odd), "from " + path)
		_gone(odd)
	var second := _version("sécond vërsion")
	check(Dlss.copy(second, dir) == "" and _is_whole(second) and _is_whole(dir), "taken along to a second version, and the first keeps its own")
	_file(Dlss.place(dir, "sl.common.dll"), [7])
	Dlss.remove(second)
	var now := _listing(second)
	check(Dlss.copy(second, dir).contains("Nothing was changed") and _listing(second) == now, "not when one there is another file", _listing(second))
	check(Dlss.look(dir)["wrong"] == ["sl.common.dll"] and not Dlss.whole(Dlss.look(dir)), "which is seen", Dlss.look(dir))
	check(Dlss.take(dir, zip) == "" and _is_whole(dir), "and put right by the zip")
	_file(Dlss.place(dir, Dlss.DLSS), [7])
	check(Dlss.whole(Dlss.look(dir)) and bool(Dlss.look(dir)["other"]), "another nvngx_dlss.dll is left to Zenith's own check")
	check(Dlss.remove(dir) == "" and _listing(dir) == before, "taken out again, Zenith's own stay", _listing(dir))
	check(Dlss.remove(dir) == "", "nothing to take out")


func _refused() -> void:
	var dir := _version("refused")
	var before := _listing(dir)
	var good := FileAccess.get_file_as_bytes(zip)
	var changed := good.duplicate()
	changed[60] = changed[60] ^ 1
	for c: Array in [
			["streamline-sdk-v2.14.16 (1).zip", good.slice(0, 900), "isn't whole"],
			["streamline-sdk-v2.14.15.zip", good.slice(0, 900), "isn't the zip that Zenith needs"],
			["streamline-sdk-v2.14.16.zip", changed, "isn't the zip that Zenith needs"],
			["ngx_dlss_demo_windows.zip", good + PackedByteArray([1]), "isn't the zip that Zenith needs"],
			["empty.zip", PackedByteArray(), "isn't the zip that Zenith needs"],
			["nvngx_dlss.dll", _bytes(Dlss.DLSS), "isn't the zip that Zenith needs"]]:
		var from := _file(work.path_join("other").path_join(c[0]), c[1])
		var why := Dlss.take(dir, from)
		check(why.contains(c[2]) and why.contains(Dlss.ZIP) and why.contains("Find again") and _listing(dir) == before, "refused, nothing is left there, and it says which zip: %s" % c[0], why)
		check(FileAccess.get_file_as_bytes(from) == c[1], "the player's file stays: %s" % c[0])
	var gone := Dlss.take(dir, work.path_join("gone.zip"))
	check(gone.contains("isn't there any more"), "a file that is gone", gone)


## 0.3.2 and 0.3.3 had the two sl files from Zenith: only one is needed, and Zenith's own aren't touched.
func _older() -> void:
	var dir := _version("older", [Dlss.CONNECTS, "sl.common.dll", "sl.dlss.dll"])
	check(Dlss.look(dir)["needs"] == [Dlss.DLSS], "0.3.3 needs one file", Dlss.look(dir))
	check(Dlss.take(dir, zip) == "" and FileAccess.get_file_as_bytes(Dlss.place(dir, Dlss.DLSS)) == _bytes(Dlss.DLSS) and FileAccess.get_file_as_string(Dlss.place(dir, "sl.dlss.dll")) == "sl.dlss.dll", "gets that one, and Zenith's own stay")
	check(Dlss.whole(Dlss.look(dir)) and Dlss.remove(dir) == "" and FileAccess.file_exists(Dlss.place(dir, "sl.common.dll")) and not FileAccess.file_exists(Dlss.place(dir, Dlss.DLSS)), "and only that one goes")


func _connecting() -> void:
	var none := _version("without", [])
	check(Dlss.take(none, zip).contains("came without Zenith's own files") and not DirAccess.dir_exists_absolute(none.path_join("vendor")), "a download without Zenith's own files can't use it", Dlss.look(none))
	for name: String in [Dlss.CONNECTS, Dlss.MANIFEST]:
		var dir := _version("less")
		DirAccess.remove_absolute(Dlss.place(dir, name))
		check(Dlss.take(dir, zip).contains("can't use DLSS") and not FileAccess.file_exists(Dlss.place(dir, Dlss.DLSS)), "nor one without " + name)
	var changed := _version("less")
	_file(Dlss.place(changed, Dlss.CONNECTS), [9])
	check(str(Dlss.look(changed)["cant"]).contains("isn't the one"), "nor one with another " + Dlss.CONNECTS, Dlss.look(changed))
	if OS.get_name() == "Windows":
		var real := _version("led to")
		var linked := _version("linked", [])
		DirAccess.make_dir_absolute(linked.path_join("vendor"))
		var at := linked.path_join(Dlss.FOLDER)
		OS.execute("cmd.exe", ["/c", "mklink", "/J", at.replace("/", "\\"), real.path_join(Dlss.FOLDER).replace("/", "\\")])
		check(Dlss.take(linked, zip).contains("is a link") and _listing(real).size() == 2, "a folder that is a link is left alone", _listing(real))
		DirAccess.remove_absolute(at)


## A disk that is full, or a file that is held: all or none.
func _writing() -> void:
	var dir := _version("writing")
	var before := _listing(dir)
	for name: String in ["sl.common.dll", "sl.dlss.dll", Dlss.DLSS, Dlss.LICENSE]:
		Paths.disk = func(path: String) -> void:
			if path.get_file().begins_with(name):
				_file(path, [1])
		var why := Dlss.take(dir, zip)
		Paths.disk = Callable()
		check(why.contains("Nothing was changed") and _listing(dir) == before, "no room for %s: none is put in" % name, [why, _listing(dir)])
	_file(Dlss.place(dir, "sl.common.dll"), [5])
	DirAccess.make_dir_absolute(Dlss.place(dir, Dlss.DLSS))  # a file can't take its place, as with one that is held
	var held := Dlss.take(dir, zip)
	check(held.contains("Nothing was changed") and FileAccess.get_file_as_bytes(Dlss.place(dir, "sl.common.dll")) == PackedByteArray([5]) and _listing(dir).size() == before.size() + 1, "one that is held: those before it are as they were", [held, _listing(dir)])
	DirAccess.remove_absolute(Dlss.place(dir, Dlss.DLSS))


func _press_and_wait(text: String, said: String) -> bool:
	return _press(_view(), text) and await _until(func() -> bool: return _view() != null and not _view().working and _texts(_view()).contains(said))


## Nothing is turned on by itself: only "Turn on DLSS" under Zenith's own question writes, what Zenith writes, and nothing else changes.
func _on_off(dir: String) -> void:
	var file := Args.value("--zenith-user-dir=").path_join("settings.cfg")
	var zenith: Object = main.zenith
	var theirs := ProjectSettings.globalize_path("res://").path_join("../../client/scripts/menu/settings_window.gd").simplify_path()
	if FileAccess.file_exists(theirs):
		check(FileAccess.get_file_as_string(theirs).contains(DlssView.UPDATER), "the question is Zenith's own, word for word")
	check(_texts(_view()).contains(DlssView.UPDATER) and _texts(_view()).contains("Use DLSS?") and not zenith.has_value("graphics", "upscaler") and not zenith.has_value("graphics", "dlss_consent"), "after Find it asks, and nothing is on yet", _texts(_view()))
	var had := FileAccess.get_file_as_string(file) if FileAccess.file_exists(file) else ""
	var focus: Control = main.get_viewport().gui_get_focus_owner()
	check(focus == null or not (focus is Button and (focus as Button).text == "Turn on DLSS"), "the keyboard isn't on the yes")
	check(not _close_shows() and focus is Button and (focus as Button).text == "Not now", "Not now has it, and there is no Close beside it")
	check(_press(_view(), "Not now") and await _until(func() -> bool: return _view() == null), "Not now closes it")
	check((FileAccess.get_file_as_string(file) if FileAccess.file_exists(file) else "") == had and not Dlss.is_on(main), "and writes nothing")
	main.close_dialog()

	# No settings file yet: made with Zenith's marks.
	DirAccess.remove_absolute(file)
	DlssView.open(main, main.installs.current())
	await _until(func() -> bool: return _view() != null)
	await _frames()
	focus = main.get_viewport().gui_get_focus_owner()
	check(not _close_shows() and focus is Button and (focus as Button).text == "Not now", "opened again, the same", focus)
	check(await _press_and_wait("Turn on DLSS", "DLSS is on.") and _close_shows() and Dlss.is_on(main), "before Zenith's first start: on", _texts(_view()))
	var cfg := ConfigFile.new()
	check(cfg.load(file) == OK and cfg.get_value("graphics", "upscaler", "") == "dlss" and cfg.get_value("graphics", "dlss_consent", false) is bool and cfg.get_value("graphics", "dlss_consent", false) and cfg.get_section_keys("graphics").size() == 2 and cfg.get_value("meta", "addons_off_by_default", false), "with both of Zenith's settings, no others, and its marks", FileAccess.get_file_as_string(file))
	check(await _press_and_wait("Turn off DLSS", "DLSS is off.") and not Dlss.is_on(main), "and off again")
	cfg = ConfigFile.new()
	check(cfg.load(file) == OK and not cfg.has_section_key("graphics", "upscaler") and not cfg.has_section_key("graphics", "dlss_consent"), "back to Zenith's default, the yes taken back")

	# A file of Zenith's: every other line stays.
	cfg = ConfigFile.new()
	for v: Array in [["meta", "windowed_resolution", ""], ["graphics", "look", "cinematic-shaders/cinematic"], ["graphics", "upscaler", "fsr3"], ["graphics", "render_scale", 0.67],
			["model_packs", "order", ["zip:Zenith \"b\".zip", "builtin:fue5"]], ["factorio", "saves", "D:\\Spiele\\日本 [x]=1"], ["interface", "note", "two\nlines ; and # these"], ["window", "place", Rect2i(1, 2, 3, 4)]]:
		cfg.set_value(v[0], v[1], v[2])
	cfg.save(file)
	var before := FileAccess.get_file_as_string(file)
	zenith._stamp = -1  # (written within the same second)
	zenith.reload()
	check(await _press_and_wait("Turn on DLSS", "DLSS is on."), "on in a file with other settings")
	var on := FileAccess.get_file_as_string(file)
	check(on == before.replace('upscaler="fsr3"', 'upscaler="dlss"').replace("render_scale=0.67\n", "render_scale=0.67\ndlss_consent=true\n"), "every other line stays as it was, quotes and all", on)
	check(await _press_and_wait("Turn off DLSS", "DLSS is off.") and FileAccess.get_file_as_string(file) == before, "off: the file is the one before, with its upscaler", FileAccess.get_file_as_string(file))

	# Zenith runs, or the file can't be written: it says so and nothing changes.
	zenith.locked = true
	check(await _press_and_wait("Turn on DLSS", "Zenith is running") and FileAccess.get_file_as_string(file) == before, "not while Zenith runs, which is said", _texts(_view()))
	zenith.locked = false
	Paths.disk = func(path: String) -> void: _file(path, [1])
	check(await _press_and_wait("Turn on DLSS", "wasn't saved") and FileAccess.get_file_as_string(file) == before and not Dlss.is_on(main), "a full disk: said, and the file is whole", _texts(_view()))
	Paths.disk = Callable()

	# What keeps it from drawing, and taking the files out.
	zenith.set_value("graphics", "renderer", "vulkan")
	check(await _press_and_wait("Turn on DLSS", "needs Direct3D 12"), "on, but with Vulkan: what to change", _texts(_view()))
	zenith.reset_value("graphics", "renderer")
	var other: Dictionary = main.installs.list().filter(func(i: Dictionary) -> bool: return i["version"] == "0.3.4")[0]
	check(await Dlss.off_without(main, str(other["dir"])) == "" and Dlss.is_on(main), "taken out of a version that isn't in use: DLSS stays on")
	check(await _press_and_wait("Remove NVIDIA's files", "DLSS is off.") and _texts(_view()).contains("Removed.") and FileAccess.get_file_as_string(file) == before, "taken out of the one in use: off, with the upscaler before", _texts(_view()))
	Dlss.take(dir, zip)
	_view()._said("", true, await Dlss.state(dir), [])
	await _automatic(dir, str(other["dir"]))
	await _before(dir)


func _close_shows() -> bool:
	return main._dialogs.find_children("*", "Button", true, false).any(func(b: Button) -> bool: return b.text == "Close" and b.is_visible_in_tree())


## Zenith's Automatic uses DLSS too, where the files and the yes are there.
func _automatic(dir: String, other: String) -> void:
	var zenith: Object = main.zenith
	var consent := func() -> bool: return bool(zenith.get_value("graphics", "dlss_consent", false))
	zenith.set_values({"graphics/upscaler": "auto", "graphics/dlss_consent": true})
	_view()._said("", true, await Dlss.state(dir), [])
	check(_texts(_view()).contains(DlssView.AUTOMATIC) and not _texts(_view()).contains("DLSS is off"), "on Automatic with the yes: it may use DLSS", _texts(_view()))
	var says := DlssView.short(await Dlss.state(dir), [], Dlss.is_on(main), Dlss.by_automatic(main))
	check(says["text"] == "Automatic may use DLSS" and says["button"] == "Change", "and the pages say so", says)
	check(await _press_and_wait("Turn off DLSS", "DLSS is off.") and not consent.call() and zenith.get_value("graphics", "upscaler") == "auto", "off: the yes taken back, Automatic stays", _texts(_view()))
	for chosen: String in ["auto", "fsr3"]:
		zenith.set_values({"graphics/upscaler": chosen, "graphics/dlss_consent": true})
		check(await Dlss.off_without(main, other) == "" and consent.call(), "%s: taken out of a version that isn't in use: the yes stays" % chosen)
		check(await _press_and_wait("Remove NVIDIA's files", "Removed.") and not consent.call() and zenith.get_value("graphics", "upscaler") == chosen, "%s: taken out of the one in use: the yes goes too" % chosen, _texts(_view()))
		Dlss.take(dir, zip)
		_view()._said("", true, await Dlss.state(dir), [])
		check(_texts(_view()).contains("Use DLSS?") and not Dlss.by_automatic(main), "%s: and with the files back it asks again" % chosen, _texts(_view()))


## Which upscaler Turn off brings back: the last one, never one from before that.
func _before(dir: String) -> void:
	var zenith: Object = main.zenith
	var before := func() -> String: return str(main.config.get_value("dlss", "before"))
	zenith.set_value("graphics", "upscaler", "fsr3")
	await _press_and_wait("Turn on DLSS", "DLSS is on.")
	check(before.call() == "fsr3" and await _press_and_wait("Turn off DLSS", "DLSS is off.") and zenith.get_value("graphics", "upscaler") == "fsr3" and before.call() == "", "the one before comes back, once", before.call())
	await _press_and_wait("Turn on DLSS", "DLSS is on.")
	# In Zenith: another one, and DLSS again later.
	var file := Args.value("--zenith-user-dir=").path_join("settings.cfg")
	for chosen: String in ["fsr1", "dlss"]:
		var cfg := ConfigFile.new()
		cfg.load(file)
		cfg.set_value("graphics", "upscaler", chosen)
		cfg.save(file)
		zenith._stamp = -1  # (written within the same second)
		main.open_page("settings")
		check(before.call() == "", "%s chosen in Zenith: the old one is forgotten" % chosen, before.call())
	_view()._said("", true, await Dlss.state(dir), [])
	check(Dlss.is_on(main) and await _press_and_wait("Turn off DLSS", "DLSS is off.") and not zenith.has_value("graphics", "upscaler"), "off then: Zenith's default", zenith.get_value("graphics", "upscaler", ""))


func _bin() -> Array:
	return Array(DirAccess.get_files_at(Content.trash_to)).filter(func(f: String) -> bool: return f.ends_with("_" + Dlss.DLSS))


## The player's own release of nvngx_dlss.dll, with the other two missing, as an update from 0.3.3 leaves it.
func _kept() -> void:
	var dir := _version("kept")
	var before := _listing(dir)
	_file(Dlss.place(dir, Dlss.DLSS), [7, 7])
	var in_bin := _bin()
	check(Dlss.take(dir, zip) == "" and _is_whole(dir) and _listing(dir).size() == before.size() + 4, "the player's own DLSS file is replaced", _listing(dir))
	var new := _bin().filter(func(f: String) -> bool: return not in_bin.has(f))
	check(new.size() == 1 and FileAccess.get_file_as_bytes(Content.trash_to.path_join(new[0] if not new.is_empty() else "")) == PackedByteArray([7, 7]) and Dlss.kept.contains("recycle bin"), "and is in the recycle bin, which is said", [new, Dlss.kept])
	check(Dlss.take(dir, zip) == "" and Dlss.kept == "" and _bin().size() == in_bin.size() + 1, "NVIDIA's same one isn't moved there")
	Bin.none = true
	for n in ["", "2"]:
		_file(Dlss.place(dir, Dlss.DLSS), [8])
		var beside: String = Dlss.DLSS + ".yours" + n
		check(Dlss.take(dir, zip) == "" and _is_whole(dir) and FileAccess.get_file_as_bytes(Dlss.place(dir, beside)) == PackedByteArray([8]) and Dlss.kept.contains(beside), "without a bin it stays beside as " + beside, [Dlss.kept, _listing(dir)])
	_file(Dlss.place(dir, Dlss.DLSS), [9])
	var now := _listing(dir)
	Paths.disk = func(path: String) -> void:
		if path.contains(".yours"):
			_file(path, [])
	var why := Dlss.take(dir, zip)
	Paths.disk = Callable()
	Bin.none = false
	check(why.contains("couldn't be kept") and why.contains("Nothing was changed") and FileAccess.get_file_as_bytes(Dlss.place(dir, Dlss.DLSS)) == PackedByteArray([9]) and _listing(dir) == now, "one that can't be kept isn't replaced", [why, _listing(dir)])


## Neither forwards nor back: what is missing is said.
func _not_back() -> void:
	var dir := _version("not back")
	_file(Dlss.place(dir, Dlss.DLSS), [7])
	Paths.disk = func(path: String) -> void:
		if path.get_file().begins_with(Dlss.LICENSE):
			DirAccess.remove_absolute(Dlss.place(dir, Dlss.DLSS) + Dlss.ENDING)
		elif path.get_file() == Dlss.DLSS + ".new":
			_file(path, [])
	var why := Dlss.take(dir, zip)
	Paths.disk = Callable()
	check(not why.contains("Nothing was changed") and why.contains(Dlss.DLSS + " is missing there now") and why.contains("Find again") and Dlss.kept.contains("recycle bin"), "an old file that can't be put back: that it is missing, and what to do", [why, Dlss.kept])
	check(Dlss.look(dir)["missing"] == Dlss.needs({}), "it is as it says", _listing(dir))
	check(Dlss.take(dir, zip) == "" and _is_whole(dir), "and Find again puts all in")
	_file(Dlss.place(dir, "sl.common.dll"), [5])
	DirAccess.remove_absolute(Dlss.place(dir, Dlss.DLSS))
	DirAccess.make_dir_absolute(Dlss.place(dir, Dlss.DLSS))
	Paths.disk = func(path: String) -> void:
		if path.get_file() == "sl.common.dll.new":
			_file(path, [])
	why = Dlss.take(dir, zip)
	Paths.disk = Callable()
	check(not why.contains("Nothing was changed") and why.contains("Some of the new files are in place already"), "a new one that stays is said too", why)
	DirAccess.remove_absolute(Dlss.place(dir, Dlss.DLSS))


# --- the pages -----------------------------------------------------------------------------------------------------

func _texts(of: Node) -> String:
	return "\n".join(of.find_children("*", "Label", true, false).map(func(l: Node) -> String: return str(l.get("text"))))


func _press(of: Node, text: String) -> bool:
	for b: Button in of.find_children("*", "Button", true, false):
		if b.text == text and not b.disabled:
			b.pressed.emit()
			return true
	return false


func _view() -> Control:
	for c: Node in main._dialogs.find_children("*", "VBoxContainer", true, false):
		if c.get_script() == DlssView:
			return c as Control
	return null


func _until(what: Callable) -> bool:
	var end := Time.get_ticks_msec() + 20000
	while not bool(what.call()) and Time.get_ticks_msec() < end:
		await process_frame
	return bool(what.call())


func _pages() -> void:
	for name in DirAccess.get_directories_at(library):
		_gone(library.path_join(name))
	var dir := _version("0.3.5")
	var old := _version("0.3.4")
	_version("0.3.3", [Dlss.CONNECTS, "sl.common.dll", "sl.dlss.dll"])
	_version("0.3.1", [])
	Dlss.take(old, zip)
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _frames()
	while main.dialog_open():
		main.close_dialog()
		await _frames()
	main.open_page("versions")
	var page: Control = main._pages["versions"][0]
	check(await _until(func() -> bool: return _texts(page).contains("NVIDIA DLSS: NVIDIA's files are there") and _texts(page).contains("Missing here, Zenith 0.3.4 has it; needs an NVIDIA RTX card") and _texts(page).contains("This download can't use it")), "Versions: there, missing, and a download that can't", _texts(page))
	main.open_page("settings", {"key": "launcher/dlss"})
	var settings: Control = main._pages["settings"][0]
	var row: Dictionary = settings._rows["launcher/dlss"]
	check((row["box"] as Control).is_visible_in_tree() and await _until(func() -> bool: return _texts(row["box"]).contains("Missing here, Zenith 0.3.4 has it")), "Settings: under Upscaling, for the version in use", _texts(row["box"]))
	check(str(settings._entries["graphics/upscaler"]["help"]).contains("under Get DLSS"), "Upscaling says where DLSS is turned on")
	Dlss.system = "no"
	var elsewhere: Control = (load("res://scripts/pages/settings.gd") as GDScript).new()
	elsewhere.app = main
	main.add_child(elsewhere)
	elsewhere.build()
	check(not elsewhere._rows.has("launcher/dlss") and not str(elsewhere._entries["graphics/upscaler"]["help"]).contains("DLSS"), "where it can't be, nothing speaks of Get DLSS", elsewhere._entries["graphics/upscaler"]["help"])
	elsewhere.queue_free()
	Dlss.system = "yes"
	check(_press(row["box"], "Get DLSS") and await _until(func() -> bool: return _view() != null), "Get DLSS opens the dialog")
	var said := _texts(main._dialogs)
	check(said.contains("under NVIDIA's licence") and said.contains(Dlss.ZIP) and said.contains("276 MB") and said.contains("by an adult") and said.contains("needs an NVIDIA RTX card") and said.contains("not made, sponsored or endorsed by NVIDIA"), "what happens, which zip, the licence, the card, and whose it is", said)
	check(opened.is_empty() and picks.is_empty() and not FileAccess.file_exists(Dlss.place(dir, Dlss.DLSS)), "nothing has happened by itself")
	check(_press(_view(), "NVIDIA's licence") and opened == [Dlss.LICENSE_PAGE], "the licence can be read first", opened)
	check(_press(_view(), "Get DLSS") and opened.back() == Dlss.DOWNLOAD and _view() != null and _texts(_view()).contains("press Find"), "the browser gets NVIDIA's zip, and the dialog stays with step 2", opened)
	check(_press(_view(), "Find") and picks.size() == 1 and picks[0][1] == OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS) and str(picks[0][0]).contains(Dlss.ZIP) and str(picks[0][2]).contains("*.zip"), "Find: the system's window, in Downloads, for zips", picks)
	await _frames()
	check(not _view().working and _press(_view(), "Find"), "closed without choosing: nothing changes, and Find again")
	answer = _file(work.path_join("old.zip"), [1, 2])
	check(_press(_view(), "Find") and await _until(func() -> bool: return _texts(_view()).contains("isn't the zip that Zenith needs")) and not FileAccess.file_exists(Dlss.place(dir, Dlss.DLSS)), "a wrong one: which it has to be", _texts(_view()))
	answer = _file(work.path_join("Mes téléchargements/日本 (1).zip"), FileAccess.get_file_as_bytes(zip))
	check(_press(_view(), "Find") and await _until(func() -> bool: return _texts(_view()).contains("You can delete the zip now")) and _is_whole(dir) and FileAccess.file_exists(answer), "the right one after it: done, and the zip stays", _texts(_view()))
	await _on_off(dir)
	check(_press(_view(), "Remove NVIDIA's files") and await _until(func() -> bool: return _texts(_view()).contains("Removed.")) and not FileAccess.file_exists(Dlss.place(dir, Dlss.DLSS)), "Remove is one button")
	check(_press(_view(), "Copy them") and await _until(func() -> bool: return _is_whole(dir) and not _view().working) and _is_whole(old), "taken along from the other version, which keeps its own")
	_press(_view(), "Remove NVIDIA's files")
	main.close_dialog()  # while it works
	check(await _until(func() -> bool: return _texts(main._toasts).contains("Removed.")), "closed meanwhile: a message says what came of it", _texts(main._toasts))
	main.game.preparing = true
	check(Dlss.in_the_way(main).contains("Close Zenith first"), "not while Zenith starts or runs")
	main.game.preparing = false
	await _alone(dir)
	main.open_page("versions")
	await _frames(20)
	var why := page._here.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.text == "Why?") as Array
	check(why.size() == 1, "a download that can't use it says why", why)
	why[0].pressed.emit()
	check(await _until(func() -> bool: return _view() != null) and _texts(_view()).contains("came without Zenith's own files") and not _press(_view(), "Get DLSS") and not _press(_view(), "Find"), "and offers no download", _texts(main._dialogs))
	main.close_dialog()
	await _frames(20)
	check(await Dlss.tip(main, dir) == "", "no hint without an RTX card")
	Dlss.card = "NVIDIA GeForce RTX 4070"
	check(await Dlss.tip(main, old) == "", "nor where the files are there")
	check((await Dlss.tip(main, dir)).contains("Settings, Get DLSS") and await Dlss.tip(main, dir) == "", "else once after an install, and never again")


## While files are put in, nothing else starts, installs, removes or puts in; also when the dialog was closed.
func _alone(dir: String) -> void:
	var started: Array = []
	main.game.run = func(exe: String, _line: PackedStringArray) -> int:
		started.append(exe)
		return -1
	var go := [false]
	var ran := [0]
	var slow := func() -> String:
		ran[0] += 1
		while not go[0]:
			OS.delay_msec(5)
		return ""
	DlssView.open(main, main.installs.current())
	await _until(func() -> bool: return _view() != null)
	_view()._work(slow, "Slow one done.")
	main.close_dialog()
	await _frames()
	check(main._play.disabled and main.game.busy_problem() == Installs.FILLING and not main.game.start() and not await main.game.play_save("x.zip") and started.is_empty(), "meanwhile Zenith isn't started", started)
	check(await main.releases.install({"version": "9.9.9"}) == Installs.FILLING, "no version is installed", main.releases.error)
	check(await main.installs.remove(dir) == Installs.FILLING and DirAccess.dir_exists_absolute(dir), "and none removed")
	check(main.under_way().contains("NVIDIA's files"), "closing the launcher asks first", main.under_way())
	DlssView._run(main, dir, weakref(self), slow, "Second one done.")
	check(ran[0] == 1 and Dlss.in_the_way(main) == Installs.FILLING, "nor a second Find or Remove", ran)
	go[0] = true
	check(await _until(func() -> bool: return _texts(main._toasts).contains("Slow one done.")) and Dlss.in_the_way(main) == "" and not main._play.disabled and main.under_way() == "", "and after it everything goes again", main.under_way())
	check(ran[0] == 1, "the second never ran", ran)
	main.releases.forget_error()


func _gone(dir: String) -> void:
	(load("res://scripts/core/releases.gd") as GDScript).call("_delete_tree", dir)
