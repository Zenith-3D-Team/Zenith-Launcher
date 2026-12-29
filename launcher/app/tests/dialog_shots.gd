extends Node
## Pictures of the questions, warnings and states that the other pictures don't reach (launcher/tools/check.py --shots):
## `res://tests/dialog_shots.tscn --position -6000,-6000 -- --shots=<dir> [--shot-size=1280x800] [--shot-scale=1.5] [--shot-new]`
## and the options of shots.tscn that keep it in a scratch folder. --shot-new: for a folder with nothing in it, as a new player
## has. --shot-dlss: only those of NVIDIA DLSS. Off the screen, never focused; headless it draws nothing. Exit code 1 when a question doesn't fit in the window.

const Args := preload("res://scripts/core/args.gd")
const Dlss := preload("res://scripts/core/dlss.gd")
const DlssView := preload("res://scripts/ui/dlss_view.gd")
const InPlace := preload("res://scripts/core/in_place.gd")
const Installs := preload("res://scripts/core/installs.gd")
const Net := preload("res://scripts/core/net.gd")
const Paths := preload("res://scripts/core/paths.gd")
const Releases := preload("res://scripts/core/releases.gd")
const NetAddress := preload("res://scripts/core/net_address.gd")
const MAIN := preload("res://scenes/main.tscn")
const LONG := "A megabase with a name that is far too long for one line"

var _out := ""
var _app: Control
var _failed := 0


func _ready() -> void:
	if Args.value("--zenith-user-dir=") == "" or Args.value("--library-dir=") == "" or Args.value("--config=") == "":
		push_error("give --zenith-user-dir, --library-dir and --config: this writes into them")
		get_tree().quit(1)
		return
	_out = Args.value("--shots=")
	DirAccess.make_dir_recursive_absolute(_out)
	var size := Args.value("--shot-size=", "1280x800")
	var w := get_window()
	w.unfocusable = true
	OS.low_processor_usage_mode = false  # else no frame is drawn, and none waited for ends, while nothing changes
	var is_new := OS.get_cmdline_user_args().has("--shot-new")
	if not is_new:
		_put_version()
	_app = MAIN.instantiate()
	add_child(_app)
	w.content_scale_factor = float(Args.value("--shot-scale=", "1"))
	w.min_size = Vector2i.ZERO  # main.gd's, for this screen's scale
	w.size = Vector2i(int(size.get_slice("x", 0)), int(size.get_slice("x", 1)))
	w.position = Vector2i(-6000, -6000)
	if OS.get_cmdline_user_args().has("--shot-dlss"):
		await _dlss()
	elif is_new:
		await _new_player()
	else:
		await _questions()
	get_tree().quit(1 if _failed > 0 else 0)


## A made-up Zenith 0.3.4, installed by the launcher, that plays Factorio's saves as they are.
func _put_version() -> void:
	var dir := Args.value("--library-dir=").path_join("0.3.4")
	for f: Array in [[Paths.program_name(), ""], ["BUILD.json", '{"version": "0.3.4", "channel": "public"}'], [Installs.MARKER, ""], [InPlace.PART, ""]]:
		var path := dir.path_join(str(f[0]))
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var o := FileAccess.open(path, FileAccess.WRITE)
		o.store_string(str(f[1]))
		o.close()
	var pack := PCKPacker.new()
	pack.pck_start(dir.path_join("Zenith.pck"))
	pack.add_file_from_buffer("res://" + InPlace.SIGN, JSON.stringify({"options": [InPlace.OPTION, InPlace.NEW_WORLD_FILE, InPlace.WORLD_MODS]}).to_utf8_buffer())
	pack.flush()


func _page(id: String, args := {}) -> Control:
	_app.call("open_page", id, args)
	return _app.get("_pages")[id][0]


func _new_player() -> void:
	await _asks("first_question", func() -> void: _app.call("_ask_network"))
	for id: String in ["play", "worlds", "addons", "packs", "screenshots", "news", "guide", "settings", "versions", "report"]:
		_page(id)
		await _shot("new_" + id)
	_page("play")
	var releases: Object = _app.get("releases")
	var job := Net.Job.new()
	job.title = "Zenith 0.3.4"
	job.size = 949755109
	releases.set("job", job)
	releases.call("_step", "Downloading")
	_app.get("net").emit_signal("job_started", job)
	await _frames()
	job.got = 412000000
	job.speed = 11400000.0
	job.state = "running"
	job.emit_signal("progress", job)
	await _shot("install_downloading")
	_page("worlds")
	await _shot("install_seen_from_worlds")
	_page("versions")
	await _shot("install_seen_from_versions")
	_page("play")
	job.state = "checking"
	job.got = job.size
	job.emit_signal("progress", job)
	await _shot("install_checking")
	job.state = "failed"
	job.error = "the server stopped answering"
	job.emit_signal("finished", job)
	releases.set("job", null)
	releases.set("step", "")
	releases.set("error", "Zenith 0.3.4 wasn't downloaded: the server stopped answering.")
	releases.emit_signal("changed")
	await _shot("install_failed")
	_page("versions")
	await _shot("install_failed_versions")
	releases.call("forget_error")
	_page("play")
	var factorio: Object = _app.get("factorio")
	factorio.set("_exe", "")
	factorio.set("_searched", true)
	_put_version()
	_page("play")
	await _shot("play_no_factorio")
	factorio.set("_exe", "C:/Games/Factorio/bin/x64/factorio.exe")
	factorio.set("_version", "2.0.76")
	_page("play")
	await _shot("play_old_factorio")
	factorio.set("_version", "2.1.28")
	_page("play")
	await _shot("play_first_world")


func _questions() -> void:
	var saves: Object = _app.get("saves")
	var worlds := _page("worlds")
	var forms: Object = worlds.get("_forms")
	await get_tree().create_timer(2.0).timeout  # the worlds are read
	var all: Array = worlds.get("_all")
	var long := {}
	for s: Dictionary in all:
		if str(s["name"]).begins_with("A megabase"):
			long = s
	var other: Dictionary = all[0]
	await _shot("worlds_in_place")
	for s: Dictionary in all:
		if str(s["name"]) == "Rocket launched":
			worlds.call("_show_save", str(s["path"]))
			await _shot("worlds_one_of_factorios")
	await _new_world(worlds)
	var had: Dictionary = InPlace._packs.duplicate()
	for key: String in had:  # as with an older Zenith
		InPlace._packs[key] = [InPlace.OPTION]
	await _asks("world_new", forms.new_world)
	InPlace._packs = had
	await _mods_of_one(all[0])
	await _asks("world_join", forms.join)
	await _asks("world_join_warning", forms.ask_public.bind("factory.example.org", "203.0.113.7"))
	await _asks("world_rename", forms.rename.bind(long))
	await _asks("world_rename_longer", forms.rename.bind(long.merged({"title": LONG + ", and then on " + LONG}, true)))
	await _asks("world_delete", forms.delete.bind(other, 2))
	await _asks("backups_none", forms.show_backups.bind({}))
	for i in 5:
		await saves.backup(str(long["path"]))
		await get_tree().create_timer(1.1).timeout  # the name has the second in it
	for s: Dictionary in all.slice(0, 5):
		await saves.backup(str(s["path"]))
	await _asks("backups_of_one", forms.show_backups.bind(long))
	await _asks("backups_all", forms.show_backups.bind({}))
	await _asks("backups_remove", forms._remove_backup.bind(saves.backups()[0]))
	await _asks("backups_limit", forms._limit_backups.bind(3))
	await _asks("backups_no_bin", func() -> void: _app.call("confirm", "Delete it for good?", "This backup can't go to a recycle bin: its drive has none, or it doesn't fit in it. It is still there. If you delete it now, it can't be brought back.", "Delete for good", "danger"))
	await _asks("folders_none", forms.folders)
	var mine := Args.value("--zenith-user-dir=").path_join("../A folder with a long name on another drive/Saves of the whole family/Factorio")
	DirAccess.make_dir_recursive_absolute(mine)
	mine = mine.simplify_path()
	DirAccess.copy_absolute(str(long["path"]), mine.path_join("From a friend.zip"))
	saves.call("add_folder", mine)
	var gone := mine.get_base_dir().path_join("Gone")
	DirAccess.make_dir_recursive_absolute(gone)
	saves.call("add_folder", gone)
	DirAccess.remove_absolute(gone)
	await _asks("folders_two", forms.folders)
	_page("worlds", {"show": "custom"})
	await get_tree().create_timer(1.0).timeout
	await _shot("worlds_custom")
	worlds.get("_search").set("text", "nothing like it")
	worlds.call("_on_search", "nothing like it")
	await _shot("worlds_nothing_found")
	worlds.get("_search").set("text", "")
	worlds.call("_on_search", "")
	_page("worlds", {"show": ""})
	worlds.call("_show_save", str(long["path"]))
	await _shot("worlds_long_name")

	var versions := _page("versions")
	var dir := str((_app.get("installs").call("current") as Dictionary)["dir"])
	var none := {"worlds": [], "addons": PackedStringArray(), "count": 5, "reset": false, "problem": ""}
	var some := {"worlds": [{"title": "First steps"}, {"title": LONG}, {"title": "Rail world"}, {"title": "Old"}, {"title": "Lakes"}, {"title": "Main bus"}, {"title": "Speedrun"}],
		"addons": PackedStringArray(["night-lamps", "my-own-shaders"]), "count": 3, "reset": true, "problem": ""}
	await _shot("versions_two")
	await _asks("remove_version", func() -> void: _app.call("ask", "Remove Zenith 0.3.4?", versions.call("_what_goes", dir, none), "Remove", "danger"))
	await _asks("remove_version_with_worlds", func() -> void: _app.call("ask", "Remove Zenith 0.3.4?", versions.call("_what_goes", dir, some), "Copy them and remove", "danger"))
	await _dlss()
	await _asks("message", func() -> void: _app.call("message", "Zenith 0.3.4 can't be removed now", "Zenith is running. Close it first."))

	var report := _page("report")
	for kind: String in ["crash", "slow", "other"]:
		report.call("_choose", kind)
		report.call("_fill_files")
		await _frames()
		(report.get("_scroll") as ScrollContainer).scroll_vertical = 9999
		await _shot("report_" + kind)
	_page("report", {"crash": 3})
	await _shot("report_after_crash")
	for i in range(1, (report.get("_tabs") as Control).get_child_count()):
		report.call("_open_tab", i)
		await get_tree().create_timer(0.6).timeout
		await _shot("report_log_%d" % i)
	report.call("_open_tab", 0)
	report.call("_steps", "C:/Pictures/Zenith-report-2026-01-03.zip", {"cut": true, "url": ""})
	await _shot("report_what_is_left")

	var play := _page("play")
	play.set("_crashed", true)
	play.call("_refresh")
	await _shot("play_after_crash")
	play.set("_crashed", false)
	_app.get("_newer").set("text", "Update launcher")
	_app.get("_newer").set("visible", true)
	_app.get("_newer_news").set("visible", true)
	for t: Array in [["Backed up.", "good"], ["Install Zenith first.", "warn"], ["Zenith 0.3.4 wasn't downloaded: the file isn't the published one (its SHA-256 differs), so it was deleted.", "bad"]]:
		_app.call("toast", t[0], t[1])
	play.call("_refresh")
	await _shot("messages")


## NVIDIA DLSS: a download that can't use it, missing with and without a card, another version that has the files, a wrong zip, and
## done. The files are made up.
func _dlss() -> void:
	var had := [Dlss.system, Dlss.card, Dlss.sums.duplicate()]
	Dlss.system = "yes"
	var library := Args.value("--library-dir=")
	var dir := library.path_join("0.3.4")
	var old := library.path_join("0.3.1")
	var put := func(path: String, text: String) -> String:
		Paths.write_file(path, text.to_utf8_buffer())
		return FileAccess.get_sha256(path)
	put.call(old.path_join(Paths.program_name()), "x")
	put.call(old.path_join("BUILD.json"), '{"version": "0.3.1"}')
	_app.get("installs").call("rescan")
	var install := {"dir": dir, "version": "0.3.4"}
	await _asks("dlss_cant", DlssView.open.bind(_app, install))
	for at: String in [dir, old]:
		put.call(Dlss.place(at, Dlss.MANIFEST), "%s  %s\n" % [put.call(Dlss.place(at, Dlss.CONNECTS), "x"), Dlss.CONNECTS])
	Dlss.card = "NVIDIA GeForce RTX 4070"
	await _asks("dlss_get", DlssView.open.bind(_app, install))
	Dlss.card = "Some other graphics card"
	for name: String in Dlss.sums.keys():
		Dlss.sums[name] = put.call(Dlss.place(old, name), name)
	await _asks("dlss_get_no_card_and_another_has_it", DlssView.open.bind(_app, install))
	Dlss.card = "NVIDIA GeForce RTX 4070"
	await _asks("dlss_wrong_zip", func() -> void:
		await get_tree().process_frame
		DlssView.open(_app, install)
		await get_tree().create_timer(0.5).timeout
		for v: Node in (_app.get("_dialogs") as Node).find_children("*", "VBoxContainer", true, false):
			if v.get_script() == DlssView:
				v.call("take_zip", old.path_join("BUILD.json")))
	_page("versions")
	await get_tree().create_timer(0.5).timeout
	await _shot("dlss_versions")
	_page("settings", {"key": "launcher/dlss"})
	await get_tree().create_timer(0.5).timeout
	await _shot("dlss_settings")
	Dlss.copy(dir, old)
	await _asks("dlss_turn_on", DlssView.open.bind(_app, install))
	Dlss.turn_on(_app)
	await _asks("dlss_on", DlssView.open.bind(_app, install))
	Dlss.turn_off(_app)
	Releases._delete_tree(dir.path_join("vendor"))
	Releases._delete_tree(old)
	Dlss.system = had[0]
	Dlss.card = had[1]
	Dlss.sums = had[2]
	_app.get("installs").call("rescan")


## Opens a question, takes its picture and closes it as Escape does.
func _asks(name: String, open: Callable) -> void:
	open.call()
	for i in 60:
		await get_tree().process_frame
		if _app.call("dialog_open"):
			break
	if not _app.call("dialog_open"):
		_failed += 1
		print("FAIL  no question came: ", name)
		return
	await _shot(name)
	var shade := (_app.get("_dialogs") as Control).get_child(-1) as Control
	var box := shade.get_child(0).get_child(0) as Control
	if not shade.get_global_rect().grow(0.5).encloses(box.get_global_rect()):
		_failed += 1
		print("FAIL  larger than the window: ", name, " ", box.get_global_rect(), " in ", shade.get_global_rect())
	while _app.call("dialog_open"):
		_app.call("close_dialog")
		await _frames()


func _frames() -> void:
	for i in 4:
		await get_tree().process_frame


## With the Factorio of this PC, where there is one.
func _new_world(worlds: Control) -> void:
	_page("worlds", {"do": "new"})
	await _frames()  # it opens a moment later
	var form: Variant = worlds.get("_form")
	if form == null:
		print("no picture of a new world: Factorio isn't here")
		return
	await _shot("world_new_waiting")
	for i in 1200:
		if form._loading == 0:
			break
		await get_tree().create_timer(0.1).timeout
	for tab: String in form._tabs:
		form.open_tab(tab)
		await _shot("world_new_" + tab.to_lower())
	form.open_tab("Resources")
	await form.preview()
	await _shot("world_new_preview")
	form._seed.text = "12"
	form._touched()
	await _shot("world_new_outdated")
	form.close()
	await _frames()


## Made-up mods in the dialog for a world's.
func _mods_of_one(save: Dictionary) -> void:
	var mod := func(title: String, version: String, game: bool) -> Dictionary: return {"title": title, "version": version, "author": "Somebody", "for": "2.1", "fits": true, "game": game, "needs": [], "stamp": "", "versions": [version]}
	var all := {"base": mod.call("Base mod", "2.1.30", true), "space-age": mod.call("Space Age", "2.1.30", true), "flib": mod.call("Factorio Library", "0.17.2", false), "long": mod.call(LONG, "1.0.0", false)}
	await _asks("world_mods", Callable(_page("worlds").get("_forms"), "show_mods").bind(save, {"why": "", "mark": "0", "mods": all, "has": {"base": true, "flib": true}, "on": {"base": true, "flib": true}, "missing": {}, "stamp": {}}))


func _shot(name: String) -> void:
	await get_tree().create_timer(0.35).timeout
	if DisplayServer.get_name() == "headless":  # only that it gets there: nothing is ever drawn
		print("no picture without a screen: ", name)
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out.path_join(name + ".png"))
	print("shot ", name)
