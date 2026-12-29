extends RefCounted
## The window opens where it was closed, as large as it was, and always whole on its screen, title bar included.

## How high a title bar may be that isn't there yet: a Linux window manager gives it one only once it is shown.
const TITLE := 40


## Puts the window back; false when it was never closed before, or its place is on no screen any more.
static func restore(w: Window, config: Object, title := 0) -> bool:
	var screens: Array[Rect2i] = []
	for i in DisplayServer.get_screen_count():
		screens.append(DisplayServer.screen_get_usable_rect(i))
	var was: Variant = config.call("get_value", "window", "place")
	var place := fitting(was if was is Rect2i else Rect2i(), screens, title)
	if not place.has_area():
		return false
	w.position = place.position
	w.size = place.size
	if bool(config.call("get_value", "window", "maximized")):
		w.mode = Window.MODE_MAXIMIZED
	return true


## How large this screen's desktop draws: 1.25 for 125 %.
static func screens_scale() -> float:
	if OS.get_name() == "macOS" or DisplayServer.get_name() == "Wayland":
		return DisplayServer.screen_get_scale()
	if OS.get_name() == "Windows":
		return DisplayServer.screen_get_dpi() / 96.0
	var said: Array = []
	if OS.get_environment("GDK_SCALE") == "":
		OS.execute("xrdb", ["-query"], said)
	return desktops_scale(OS.get_environment("GDK_SCALE"), str(said[0]) if not said.is_empty() else "")


## The same on X11, from the desktop's own settings: the variable GDK_SCALE, else Xft.dpi in what `xrdb -query` says, which
## GNOME, KDE and the others set. Godot's screen_get_dpi() is a sum with the monitor's millimetres there, which are
## a laptop's 160 at 100 % and nonsense on others.
static func desktops_scale(gdk_scale: String, xrdb: String) -> float:
	if gdk_scale.is_valid_float() and float(gdk_scale) > 0.0:
		return float(gdk_scale)
	for line in xrdb.split("\n"):
		if line.begins_with("Xft.dpi:") and float(line.get_slice(":", 1)) > 0.0:
			return float(line.get_slice(":", 1)) / 96.0
	return 1.0


static func title_height(w: Window, scale: float) -> int:
	var has := w.position.y - w.get_position_with_decorations().y
	return has if has > 0 or OS.get_name() != "Linux" else int(TITLE * maxf(scale, 1.0))


## What of a screen a window's inside may take when its title bar stands above it.
static func room(usable: Rect2i, title: int) -> Rect2i:
	return Rect2i(usable.position + Vector2i(0, title), usable.size - Vector2i(0, title)) if usable.size.y > title else usable


## A window that was never closed before: in the middle of `of`, as large as wanted or as there is room for.
static func first(wanted: Vector2i, of: Rect2i) -> Rect2i:
	var size := wanted.min(of.size) if of.has_area() else wanted
	return Rect2i(of.position + (of.size - size) / 2, size)


## The window `at` (its inside) with its frame round it, moved and made smaller until the frame is on `usable`.
static func inside(at: Rect2i, frame: Rect2i, usable: Rect2i) -> Rect2i:
	var size := frame.size.min(usable.size)
	var to := frame.position.clamp(usable.position, usable.end - size)
	return Rect2i(to + (at.position - frame.position), at.size - (frame.size - size))


static func keep(w: Window, config: Object) -> void:
	var large := w.mode == Window.MODE_MAXIMIZED
	if w.mode == Window.MODE_WINDOWED:
		_note(config, "place", Rect2i(w.position, w.size))
	if large or w.mode == Window.MODE_WINDOWED:
		_note(config, "maximized", large)


static func _note(config: Object, key: String, value: Variant) -> void:
	if config.call("get_value", "window", key) != value:
		config.call("set_value", "window", key, value)


## `was`, with a title bar of `title` above it, cut to the screen the middle of its upper edge is on; nothing when that is on none.
static func fitting(was: Rect2i, screens: Array[Rect2i], title := 0) -> Rect2i:
	if not was.has_area():
		return Rect2i()
	var top := was.position + Vector2i(was.size.x / 2, 0)
	for s in screens:
		if s.has_point(top):
			var of := room(s, title)
			var size := was.size.min(of.size)
			return Rect2i(was.position.clamp(of.position, of.end - size), size)
	return Rect2i()
