extends RefCounted
## The launcher in the applications menu of a Linux desktop: a small text file there, which only the player's own switch
## in Settings makes and takes away. It names the program where it is now, so after moving the folder the switch is off
## again, and the menu shows no entry whose program is gone.

const Paths := preload("res://scripts/core/paths.gd")

const FILE := "applications/zenith-launcher.desktop"
const ICON := "zenith-launcher.png"
## Its lines, and not one text over several: that would have this script's line ends, which are Windows' in a checkout there.
const LINES := ["[Desktop Entry]", "Type=Application", "Version=1.0", "Name=Zenith Launcher", "Comment=Installs, updates and starts Zenith, the 3D client for Factorio",
	"Exec=%s", "TryExec=%s", "Icon=%s", "Terminal=false", "StartupNotify=false", "StartupWMClass=Zenith Launcher", "Categories=Game;", ""]

## Tests: a folder in place of the user's data folder, and a program.
static var data_dir := OS.get_data_dir()
static var program := OS.get_executable_path()


## Only the packed launcher on Linux has one: from the sources the program is Godot.
static func possible() -> bool:
	return OS.get_name() == "Linux" and OS.has_feature("template")


static func file() -> String:
	return data_dir.path_join(FILE)


static func icon() -> String:
	return data_dir.path_join("icons").path_join(ICON)


static func text() -> String:
	return "\n".join(PackedStringArray(LINES)) % [quoted(program), escaped(program), escaped(icon())]


## Whether the menu has this very launcher.
static func there() -> bool:
	return FileAccess.file_exists(file()) and FileAccess.get_file_as_string(file()) == text()


## "" or why not.
static func set_on(on: bool) -> String:
	if not on:
		for path: String in [file(), icon()]:
			if FileAccess.file_exists(path) and DirAccess.remove_absolute(path) != OK:
				return "%s couldn't be removed." % path
		return ""
	for path: String in [file(), icon()]:
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var picture := (load("res://assets/icon.png") as Texture2D).get_image()
	picture.resize(256, 256, Image.INTERPOLATE_LANCZOS)
	return "" if Paths.write_file(icon(), picture.save_png_to_buffer()) and Paths.write_file(file(), text().to_utf8_buffer()) else "The entry couldn't be written to %s." % file().get_base_dir()


## A path as these files want it (freedesktop.org, Desktop Entry Specification): a backslash is written twice.
static func escaped(path: String) -> String:
	return path.replace("\\", "\\\\")


## The same as a command: in quotes, with what a shell would read in them marked, and % twice. GNOME and KDE look for the program
## before they read %% as %, and show no entry whose program isn't there: then it is `env`, which is, and starts this one.
static func quoted(path: String) -> String:
	var by := "env " if path.contains("%") else ""
	for ch: String in ["\\", "\"", "`", "$"]:
		path = path.replace(ch, "\\" + ch)
	return by + "\"%s\"" % escaped(path).replace("%", "%%")
