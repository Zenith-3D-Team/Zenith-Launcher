extends SceneTree
## What is different on Linux, tried on any system: the parts say which system they mean where it matters, and here it is
## always Linux. What only a Linux can show is in launcher/tools/linux_trial.py. Headless and offline, as core_test.gd.

const Args := preload("res://scripts/core/args.gd")
const BugReport := preload("res://scripts/core/bug_report.gd")
const Config := preload("res://scripts/core/config.gd")
const Factorio := preload("res://scripts/core/factorio.gd")
const Game := preload("res://scripts/core/game.gd")
const MenuEntry := preload("res://scripts/core/menu_entry.gd")
const Paths := preload("res://scripts/core/paths.gd")
const Releases := preload("res://scripts/core/releases.gd")
const Saves := preload("res://scripts/core/saves.gd")
const Ui := preload("res://scripts/ui/ui.gd")
const ZenithSettings := preload("res://scripts/core/zenith_settings.gd")

const LINUX := "Linux"


## What main.gd is to the parts.
class App extends Node:
	var config: RefCounted
	var zenith: RefCounted
	var factorio: RefCounted
	var game: Node


var _passed := 0
var _failed := 0
var _scratch := ""
var _app: App


func check(ok: bool, what: String, got: Variant = null) -> void:
	_passed += int(ok)
	_failed += int(not ok)
	print(("ok    " if ok else "FAIL  ") + what + ("" if ok or got == null else ": %s" % [got]))


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_scratch = Args.value("--scratch=").replace("\\", "/").trim_suffix("/")
	if _scratch.length() < 8 or not Args.value("--config=").replace("\\", "/").begins_with(_scratch + "/"):
		print("FAIL  every folder must be in --scratch=<dir>")
		quit(1)
		return
	OS.set_environment("HOME", _scratch.path_join("home"))
	OS.unset_environment("APPDATA")
	_app = App.new()
	root.add_child(_app)
	_app.config = Config.new()
	_app.zenith = ZenithSettings.new()
	_app.factorio = Factorio.new()
	_app.factorio.set("app", _app)
	_app.game = Game.new()
	_app.game.set("app", _app)
	_factorio()
	_picking()
	_unpacking()
	_room()
	await _starting()
	_processes()
	_private()
	_long_names()
	_words()
	_menu()
	_app.game.free()
	print("%d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


static func _write(path: String, text := "x") -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)


## A made-up Factorio in `dir`; its program.
static func _install(dir: String, program := "factorio", version := "2.1.30") -> String:
	_write(dir.path_join("data/base/info.json"), JSON.stringify({"version": version}))
	_write(dir.path_join("bin/x64").path_join(program))
	return dir.path_join("bin/x64").path_join(program)


# --- finding Factorio ----------------------------------------------------------------------------------------------

func _factorio() -> void:
	var home := _scratch.path_join("home")
	check(Factorio._answer_for("", LINUX) == ["", "", false], "no Factorio anywhere")
	# The last place it looks in comes first, so that each is found before those that are there already.
	for at: Array in [["GOG Games/Factorio/game", "GOG's"], ["Games/factorio", "a download from factorio.com"], ["factorio", "one unpacked in the home folder"]]:
		var alone := _install(home.path_join(str(at[0])))
		check(Factorio._answer_for("", LINUX) == [alone, "2.1.30", false], "%s is found" % at[1], Factorio._answer_for("", LINUX))
	DirAccess.make_dir_recursive_absolute(home.path_join("Games/factorio/data/base/graphics/icons"))
	check(Factorio._answer_for("", LINUX)[0] == home.path_join("Games/factorio/bin/x64/factorio"), "a whole one is taken before one for servers in an earlier place", Factorio._answer_for("", LINUX))
	for at: Array in [["snap/steam/common/.local/share/Steam", "Steam from Snap"], [".var/app/com.valvesoftware.Steam/.local/share/Steam", "Steam from Flatpak"],
			[".local/share/Steam", "Steam"], [".steam/steam", "Steam's own link"]]:
		var steam := home.path_join(str(at[0]))
		var library := _scratch.path_join("mnt/Spiele übrig %d" % str(at[0]).length())
		_write(steam.path_join("steamapps/libraryfolders.vdf"), "\"libraryfolders\"\n{\n\t\"0\"\n\t{\n\t\t\"path\"\t\t\"%s\"\n\t}\n\t\"1\"\n\t{\n\t\t\"path\"\t\t\"%s\"\n\t}\n}\n" % [steam, library])
		var there := _install(library.path_join("steamapps/common/Factorio"))
		check(Factorio._answer_for("", LINUX) == [there, "2.1.30", false], "the one in another library of %s is found" % at[1], Factorio._answer_for("", LINUX))

	# Steam told to use Proton brings the one for Windows.
	var both := _install(home.path_join(".steam/steam/steamapps/common/Factorio"), "factorio.exe")
	check(str(Factorio._answer_for("", LINUX)[0]) == _scratch.path_join("mnt/Spiele übrig 12/steamapps/common/Factorio/bin/x64/factorio"), "the one for Linux is taken, not the one for Windows before it")
	check(Factorio._answer_for(both, LINUX) == ["", "", true] and Factorio._answer_for(both.path_join("../../..").simplify_path(), LINUX) == ["", "", true], "the one for Windows isn't taken when it is chosen, and is known for what it is")
	check(str(Factorio._answer_for(both, "Windows")[0]) == both, "on Windows it is the right one")
	OS.set_environment("HOME", _scratch.path_join("proton"))
	_install(_scratch.path_join("proton/.local/share/Steam/steamapps/common/Factorio"), "factorio.exe")
	check(Factorio._answer_for("", LINUX) == ["", "", true], "with nothing but the one for Windows, it says so")
	_app.factorio.call("_take", ["", "", true])
	_app.factorio.set("_searched", true)
	check(str(_app.factorio.call("problem")).contains("Proton"), "and what to do about it")
	OS.set_environment("HOME", home)

	# Zenith is told which one it is, unless its own setting or the player's options say.
	var flatpak := home.path_join(".var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/common/Factorio/bin/x64/factorio")
	_app.factorio.call("_take", [flatpak, "2.1.30", false])
	check(_app.game.call("factorio_option", LINUX) == ["--factorio=" + flatpak] and (_app.game.call("factorio_option", "Windows") as Array).is_empty(), "Zenith on Linux is told where Factorio is")
	check(Game.command("--factorio=/mine", ["--menu-new=A", "--factorio=/found"]) == PackedStringArray(["--", "--factorio=/mine", "--menu-new=A", "--factorio=/found"]), "the player's own option comes before it")
	var dirs: Array = _app.factorio.call("write_dirs")
	check(dirs[0] == home.path_join(".var/app/com.valvesoftware.Steam/.factorio") and dirs.has(home.path_join(".factorio")) and dirs.has(home.path_join("snap/steam/common/.factorio")), "a Factorio from Flatpak has its saves in Flatpak's folder", dirs)
	_app.factorio.call("_take", [_scratch.path_join("mnt/x/bin/x64/factorio"), "2.1.30", false])
	check((_app.factorio.call("write_dirs") as Array)[0] == home.path_join(".factorio"), "any other in the home folder")
	_app.zenith.call("set_value", "factorio", "executable", "/chosen/factorio")
	check((_app.game.call("factorio_option", LINUX) as Array).is_empty(), "nothing is said over the player's own choice")
	_app.zenith.call("reset_value", "factorio", "executable")


## Without the desktop's own dialog the folder is chosen, by clicking alone.
func _picking() -> void:
	var Picker: GDScript = load("res://scripts/ui/picker.gd")
	var filters := PackedStringArray(["factorio;Factorio"])
	var own: FileDialog = Picker.dialog("Choose it", _scratch, filters, false)
	check(own.file_mode == FileDialog.FILE_MODE_OPEN_DIR and own.show_hidden_files and not own.use_native_dialog, "Godot's own dialog takes the folder and shows hidden ones")
	var said := [""]
	var program := _install(_scratch.path_join("picked/Factorio"))
	own.current_dir = program.get_base_dir()
	own.dir_selected.connect(func(path: String) -> void: said[0] = path)
	root.add_child(own)
	own.get_ok_button().pressed.emit()
	check(Factorio._in_folder(str(said[0]).trim_suffix("/"), LINUX) == program, "its button gives the folder, and Factorio is found in it", said)
	own.free()
	var native: FileDialog = Picker.dialog("Choose it", _scratch, filters, true)
	check(native.file_mode == FileDialog.FILE_MODE_OPEN_FILE and native.use_native_dialog, "the system's dialog still takes the program")
	native.free()


# --- installing ----------------------------------------------------------------------------------------------------

func _unpacking() -> void:
	var one := _scratch.path_join("bin one")
	var two := _scratch.path_join("bin-two")
	var path := "/not/there:%s:%s:" % [one, two]
	if not one.contains(":"):  # on Windows a drive's colon cuts the made-up PATH, so only a Linux tries this
		check(Releases.unpacker("a.zip", "b", LINUX, path).is_empty(), "with no program for zips Godot's reader does it")
		_write(two.path_join("bsdtar"))
		check(Releases.unpacker("a.zip", "b", LINUX, path) == [two.path_join("bsdtar"), ["-xf", "a.zip", "-C", "b"]], "bsdtar does it")
		_write(two.path_join("unzip"))
		check(Releases.unpacker("a.zip", "b", LINUX, path) == [two.path_join("unzip"), ["-q", "-o", "a.zip", "-d", "b"]], "unzip is taken first")
	check(Releases.unpacker("a.zip", "b", LINUX, "").is_empty(), "nor without a PATH")
	for r: Array in [[0x1B6, false, 0x1A4], [0x1B6, true, 0x1ED], [0x1FF, false, 0x1ED], [0x180, true, 0x1C0], [0x1A4, false, 0x1A4]]:
		check(Releases.rights(r[0], r[1]) == r[2], "rights %o become %o%s" % [r[0], r[2], " for a program" if r[1] else ""], "%o" % Releases.rights(r[0], r[1]))
	var dir := _scratch.path_join("rights")
	for f: Array in [["Zenith.x86_64", PackedByteArray([0x7f, 0x45, 0x4c, 0x46, 2, 1]), true], ["server/run-headless.sh", "#!/usr/bin/env bash\n".to_utf8_buffer(), true],
			["libbelt_sim.so", PackedByteArray([0x7f, 0x45, 0x4c, 0x46, 2, 1]), false], ["README.txt", "# not a script\n".to_utf8_buffer(), false], ["empty", PackedByteArray(), false]]:
		var file := dir.path_join(f[0])
		DirAccess.make_dir_recursive_absolute(file.get_base_dir())
		FileAccess.open(file, FileAccess.WRITE).store_buffer(f[1])
		check(Releases.is_program(file) == f[2], "%s %s the right to run" % [f[0], "gets" if f[2] else "doesn't get"])
		if OS.get_name() != "Windows":
			FileAccess.set_unix_permissions(file, 0x1B6)  # rw-rw-rw-, as from a zip made on Windows
			Releases.give_rights(dir)
			check(int(FileAccess.get_unix_permissions(file)) == (0x1ED if f[2] else 0x1A4), "and has it on the disk, for all who may read it", FileAccess.get_unix_permissions(file))


func _room() -> void:
	check(Releases.same_disk("/home/a/.cache", "/mnt/games/Zenith", 5 << 30, 700 << 30, LINUX) == false, "two disks are told apart by what is free on them")
	check(Releases.same_disk("/home/a/.cache", "/var/games", 5 << 30, (5 << 30) - 4096, LINUX), "two folders on one disk by the same")
	check(not Releases.same_disk("/home/a", "/hdd/Zenith", 5 << 30, 700 << 30, LINUX), "not by how their names begin")
	# X11 divides by a monitor's size in mm. A virtual one has none, and Godot answers the smallest number there is.
	var main: GDScript = load("res://scripts/main.gd")
	check(float(main.call("scale_for", -2147483648 / 96.0, Vector2(1920, 1200))) == 1.0, "a screen that doesn't say how large it is counts as an ordinary one")
	var deck := float(main.call("scale_for", 215 / 96.0, Vector2(1280, 726)))
	check(deck > 1.0 and 960 * deck <= 1280.01 and 620 * deck <= 726.01, "the smallest window fits on a Steam Deck's desktop", deck)
	var Place: GDScript = load("res://scripts/ui/window_place.gd")
	for d: Array in [["", "Xft.dpi:\t192\nXft.hinting:\t1\n", 2.0, "Xft.dpi"], ["", "Xft.dpi: 120", 1.25, "125 %"], ["2", "Xft.dpi: 96", 2.0, "GDK_SCALE before it"], ["", "*background: black\n", 1.0, "a desktop that says nothing"], ["x", "", 1.0, "nonsense"]]:
		check(Place.desktops_scale(d[0], d[1]) == d[2], "the desktop's scale: %s" % d[3], Place.desktops_scale(d[0], d[1]))
	for c: Array in [[Rect2i(0, 0, 1920, 1080), 1.0, "a 14 inch laptop, full HD"], [Rect2i(0, 0, 1280, 800), 1.0, "a Steam Deck's desktop"], [Rect2i(0, 27, 1366, 741), 1.0, "a small laptop with a bar on top"],
			[Rect2i(0, 0, 3840, 2160), 2.0, "4K at 200 %"], [Rect2i(1920, -200, 1920, 1040), 1.75, "a second screen at 175 %"], [Rect2i(0, 0, 1024, 600), 1.0, "a netbook"]]:
		var title := int(40 * float(c[1]))
		var room: Rect2i = Place.room(c[0], title)
		var s := float(main.call("scale_for", c[1], Vector2(room.size)))
		var at: Rect2i = Place.first(Vector2i(Vector2(1280, 800) * s), room)
		var frame := Rect2i(at.position - Vector2i(0, title), at.size + Vector2i(0, title))
		check((c[0] as Rect2i).encloses(frame) and at.size.x >= floori(960 * s) and at.size.y >= floori(620 * s), "the first window is whole on %s, its title bar too" % c[2], [frame, s])
	var usable := Rect2i(0, 0, 1280, 800)
	check(Place.inside(Rect2i(0, 0, 1280, 800), Rect2i(-1, -30, 1282, 831), usable) == Rect2i(1, 30, 1278, 769), "a frame that comes later and is outside is brought in", Place.inside(Rect2i(0, 0, 1280, 800), Rect2i(-1, -30, 1282, 831), usable))
	check(Place.inside(Rect2i(100, 130, 900, 600), Rect2i(100, 100, 900, 630), usable) == Rect2i(100, 130, 900, 600), "and one that fits stays")
	check(Releases.same_disk("C:/a", "c:/b", 1, 1 << 40, "Windows") and not Releases.same_disk("C:/a", "D:/b", 1, 1, "Windows"), "on Windows by the drive's letter")


# --- starting ------------------------------------------------------------------------------------------------------

func _starting() -> void:
	check(Game.may_run(0x1ED) and Game.may_run(0x1C0) and not Game.may_run(0x1A4) and not Game.may_run(0), "whether a file may be run")
	check(Game.never_ran(9, 700, "", LINUX) and not Game.never_ran(9, 60000, "", LINUX) and not Game.never_ran(1, 700, "", LINUX) and not Game.never_ran(9, 700, "", "Windows"), "a program Linux refused to start isn't one that crashed")
	check(not Game.never_ran(9, 1500, "Godot Engine v4.8\n[shader-refresh] started again as process 77; this one ends now\n", LINUX), "nor one that started itself again at once, and ended itself for that")
	var client := FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../../client/scripts/menu/quit_trace.gd").simplify_path())
	check(client.contains("return \"" + Game.QUIT), "Zenith begins that line as the launcher thinks")
	await _ends()
	if OS.get_name() == "Windows":
		check(Game.rights_problem("C:/x/Zenith.exe") == "", "Windows knows no such right")
		return
	var program := _scratch.path_join("no right/Zenith.x86_64")
	_write(program, "#!/bin/sh\n")
	FileAccess.set_unix_permissions(program, 0x1A4)
	check(Game.rights_problem(program) == "" and Game.may_run(int(FileAccess.get_unix_permissions(program))), "a program without the right to run gets it back")
	FileAccess.set_unix_permissions(program, 0x1A4)
	var refuses := func(_file: String, _rights: int) -> int: return ERR_UNAUTHORIZED  # (root may do anything, so the system can't be asked)
	check(Game.rights_problem(program, refuses).contains("chmod +x"), "where that can't be done it says what to do")


func _processes() -> void:
	var proc := _scratch.path_join("proc")
	for p: Array in [["1", "(systemd) S 0 1 1"], ["12", "(Zenith.x86_64) Z 1 12 12"], ["34", "(Zenith.x86_64) S 1 34 34"], ["56", "(a (very) odd) R 1 56"], ["78", ""]]:
		_write(proc.path_join(p[0]).path_join("stat"), "%s %s\n" % [p[0], p[1]] if p[1] != "" else "")
	_write(proc.path_join("sys/x"))
	check(Game.named_in_proc(proc, "zenith.x86_64", 1) == 34, "a Zenith that runs is found, not one that only waits to be taken off the list", Game.named_in_proc(proc, "zenith.x86_64", 1))
	check(Game.named_in_proc(proc, "zenith.x86_64", 34) == -1 and Game.named_in_proc(proc, "zenith-launcher.x86_64", 1) == -1, "nor this one, nor another program")
	# Another user's Zenith, or one in another folder, has the same name.
	var programs := {12: "/home/me/Z/Zenith.x86_64", 34: "/home/other/Z/Zenith.x86_64"}
	var program_of := func(_proc: String, pid: int) -> String: return str(programs.get(pid, ""))
	check(Game.named_in_proc(proc, "zenith.x86_64", 1, "/home/me/Z/Zenith.x86_64", program_of) == -1, "another folder's Zenith isn't this one started again")
	programs[34] = ""
	check(Game.named_in_proc(proc, "zenith.x86_64", 1, "/home/me/Z/Zenith.x86_64", program_of) == -1, "nor another user's, which nobody may look at")
	for said: String in ["/home/me/Z/Zenith.x86_64", "/home/me/Z/Zenith.x86_64 (deleted)"]:
		programs[34] = said
		check(Game.named_in_proc(proc, "zenith.x86_64", 1, "/home/me/Z/Zenith.x86_64", program_of) == 34, "but %s is" % said)
	var links := {"/home/me": "/mnt/big/me", "/mnt/big/me/Z": "../Zenith"}
	check(Game.real_path("/home/me/Z/a/Zenith.x86_64", func(at: String) -> String: return str(links.get(at, ""))) == "/mnt/big/Zenith/a/Zenith.x86_64", "links on the way are followed, as the system does")
	check(Game.real_path("/a/b", func(at: String) -> String: return "/a/b" if at == "/a/b" else "").begins_with("/a/b"), "one that leads to itself ends")
	var long := "/" + "x".repeat(300)
	check(Game.same_file(long.left(256), long) and not Game.same_file("/x", long), "a path longer than Godot reads")
	check(Game._name_in_proc(proc, 56) == "a (very) odd" and Game._name_in_proc(proc, 78) == "" and Game._name_in_proc(proc, 99) == "", "any name, and none for one that is gone")
	check(Game._same_program("Zenith-Launcher", "zenith-launcher.x86_64") and not Game._same_program("Zenith", "zenith.x86_64"), "a name cut at 15 letters still counts")


## One started here ends with a code that isn't 0.
func _ends() -> void:
	var said: Array = []
	_app.game.connect("ended", func(code: int) -> void: said.append([code, int(_app.game.get("raw_code"))]))
	_app.game.set("ask_named", func(_exe: String) -> int: return -1)
	var log_file := Paths.zenith_logs_dir().path_join("godot.log")
	var quit := "menu: in the game\r\n[quit] main menu Exit; uptime 71.2 s; game joined: yes\r\nmenu: ending server pid 7 as the client exits\r\n"
	var now := int(Time.get_unix_time_from_system())
	for c: Array in [[139, quit, 0, 0, "a crash after Zenith was asked to end isn't told as one"], [9, quit, 0, 0, "nor is one that took too long to end"],
			[139, "menu: in the game\nit says [quit] in a line\n", 0, 139, "one in the middle of a game is"], [139, quit, 100, 139, "and an older run's log says nothing about it"],
			[139, "x".repeat(300000) + "\n" + quit, 0, 0, "the line is found at the end of a long log"], [139, "", 0, 139, "a crash before the first line stays one"]]:
		_write(log_file, c[1])
		_app.game.set("_started_on", now + int(c[2]))
		_app.game.set("_lasted", 90000)
		_app.game.set("_ours", true)
		said.clear()
		await _app.game.call("_after", "/x/Zenith.x86_64", c[0])
		check(said == [[c[3], c[0]]] and int(_app.game.get("last_code")) == c[3], c[4], said)
	DirAccess.remove_absolute(log_file)


# --- the bug report --------------------------------------------------------------------------------------------------

func _private() -> void:
	check(BugReport.pc_name(["", "", "werkstatt.fritz.box", "other"]) == "werkstatt" and BugReport.pc_name(["", ""]) == "", "the computer's name, without its network's")
	var b := BugReport.new()
	b.app = _app
	b.who = {"home": "/home/" + "jo", "user": "jo", "pc": "werkstatt"}
	var out := b.redact("/home/" + "jo/.local/share/x on werkstatt.fritz.box, /run/media/" + "jo/USB 1/a, /media/" + "jo/b, /mnt/games, res://assets/media/logo.png")
	check(out == "/home/<user>/.local/share/x on <pc>.fritz.box, /run/media/<user>/USB 1/a, /media/<user>/b, /mnt/games, res://assets/media/logo.png", "home, computer and USB drives", out)
	b.who = {"home": "/var/home/" + "jo.q", "user": "jo.q", "pc": "fedora"}
	out = b.redact("/var/home/" + "jo.q/x /home/" + "jo.q/y Fedora Linux 43")
	check(out == "/home/<user>/x /home/<user>/y Fedora Linux 43", "a home folder elsewhere, and a computer's name that every Fedora has", out)
	check(BugReport.linux_name("Linux", "Ubuntu 24.04.1 LTS", "24.04", "ubuntu:GNOME", "wayland") == "Linux, Ubuntu 24.04.1 LTS, ubuntu:GNOME (wayland)", "Ubuntu by its name")
	check(BugReport.linux_name("Linux", "Fedora Linux", "43 (Workstation Edition)", "KDE", "x11") == "Linux, Fedora Linux 43 (Workstation Edition), KDE (x11)", "Fedora with its version")
	check(BugReport.linux_name("Linux", "Arch Linux", "#1 SMP PREEMPT_DYNAMIC Mon", "", "") == "Linux, Arch Linux, unknown desktop (unknown session)", "Arch, which has none")


# --- worlds ----------------------------------------------------------------------------------------------------------

func _long_names() -> void:
	var name := Saves.clean_name("世界".repeat(60))
	check(name.to_utf8_buffer().size() <= 200 and name.length() > 60 and Saves.name_problem(name) == "", "a long name in letters of three bytes fits on a Linux disk, with a backup's date after it", [name.length(), name.to_utf8_buffer().size()])
	check(Saves.clean_name("a".repeat(120)).length() == 100, "one in plain letters is as long as before")
	_write(_scratch.path_join("names").path_join(name + " 2026-01-02 10-00 (2).zip.part"))
	check(FileAccess.file_exists(_scratch.path_join("names").path_join(name + " 2026-01-02 10-00 (2).zip.part")), "and can be written")


# --- what it says ----------------------------------------------------------------------------------------------------

func _words() -> void:
	check(not Ui.bin_note(LINUX).contains("deleted") and Ui.bin_note("Windows").contains("deleted for good") and Ui.BIN_NOTE == Ui.bin_note(), "on Linux nothing that is removed is gone at once, and it says no such thing")


# --- the applications menu -------------------------------------------------------------------------------------------

func _menu() -> void:
	check(not MenuEntry.possible(), "from the sources the launcher offers no entry in the menu")
	MenuEntry.data_dir = _scratch.path_join("data ü")
	MenuEntry.program = "/home/jo/My Games/100% \"$x\"/Zenith-Launcher.x86_64"
	Paths.disk = func(path: String) -> void: FileAccess.open(path, FileAccess.WRITE).close()  # full: nothing arrives
	check(MenuEntry.set_on(true) != "" and not MenuEntry.there() and not FileAccess.file_exists(MenuEntry.file()), "on a full disk there is no entry, and it is said")
	Paths.disk = Callable()
	check(not MenuEntry.there() and MenuEntry.set_on(false) == "", "none is there, and taking none away is fine")
	check(MenuEntry.set_on(true) == "" and MenuEntry.there(), "it is made")
	var said := FileAccess.get_file_as_string(MenuEntry.file())
	check(said.contains("\nExec=env \"/home/jo/My Games/100%% \\\\\"\\\\$x\\\\\"/Zenith-Launcher.x86_64\"\n"), "with the program's path in quotes, marked as a desktop reads it, and by env because of its %", said)
	check(said.contains("\nTryExec=/home/jo/My Games/100% \"$x\"/Zenith-Launcher.x86_64\n") and said.contains("\nStartupWMClass=%s\n" % ProjectSettings.get_setting("application/config/name")), "and the name its window has", said)
	check(not said.contains("\r") and Image.load_from_file(MenuEntry.icon()).get_size() == Vector2i(256, 256), "with a picture")
	MenuEntry.program = "/home/jo/elsewhere/Zenith-Launcher.x86_64"
	check(not MenuEntry.there(), "it isn't this launcher's after the folder was moved")
	check(MenuEntry.text().contains("\nExec=\"/home/jo/elsewhere/Zenith-Launcher.x86_64\"\n"), "without a % in its path the program is started itself")
	check(MenuEntry.set_on(true) == "" and MenuEntry.there() and MenuEntry.set_on(false) == "" and not FileAccess.file_exists(MenuEntry.file()) and not FileAccess.file_exists(MenuEntry.icon()), "made again and taken away")
