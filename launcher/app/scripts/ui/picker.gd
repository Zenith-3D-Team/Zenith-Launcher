extends RefCounted
## The system's own window for choosing a folder or a file. A Linux without a desktop portal has none, and Godot's stands in:
## its Open does nothing for a file it has marked by itself, so there the folder is chosen, which every caller takes as well.


## `from` is any control in the window. With `filters` a file is chosen, else a folder; `then` gets its path.
static func pick(from: Control, heading: String, start: String, then: Callable, filters := PackedStringArray()) -> void:
	var d := dialog(heading, start, filters, DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE))
	var chosen := func(path: String) -> void:
		d.queue_free()
		then.call(path)
	d.dir_selected.connect(chosen)
	d.file_selected.connect(chosen)
	d.canceled.connect(d.queue_free)
	from.add_child(d)
	d.popup_centered(Vector2i(900, 600).min(from.get_window().size - Vector2i(40, 60)))


static func dialog(heading: String, start: String, filters: PackedStringArray, native: bool) -> FileDialog:
	var d := FileDialog.new()
	d.use_native_dialog = true
	d.access = FileDialog.ACCESS_FILESYSTEM
	d.file_mode = FileDialog.FILE_MODE_OPEN_DIR if filters.is_empty() or not native else FileDialog.FILE_MODE_OPEN_FILE
	d.filters = filters
	d.title = heading
	if not native:
		d.use_native_dialog = false
		d.show_hidden_files = true  # Steam's folders are in some
		if not filters.is_empty():
			d.title = heading + ": open its folder, then Select Current Folder"
		if start == "":
			start = OS.get_environment("HOME" if OS.get_name() != "Windows" else "USERPROFILE")
	if start != "" and DirAccess.dir_exists_absolute(start):
		d.current_dir = start
	return d
