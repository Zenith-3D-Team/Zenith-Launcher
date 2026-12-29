extends SceneTree
## The launcher asked by tools/real_saves.py: chooses a version, presses Play for a save, Continue or New world, and says with
## which options it would start Zenith, what it shows, and whether it asked anything. It starts nothing itself.
##   -s res://tests/real_saves.gd -- --version-dir=<dir> [--play=<save> | --new=<name> | --continue] [--extra=<options>] [--words=<save>] ...

const Args := preload("res://scripts/core/args.gd")
const InPlace := preload("res://scripts/core/in_place.gd")


func _initialize() -> void:
	_run()


func _run() -> void:
	InPlace.on = true
	var main: Control = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	for i in 4:
		await process_frame
	while main.dialog_open():  # the first start's question
		main.close_dialog()
		await process_frame
	main.installs.add_folder(Args.value("--version-dir="))  # "" or that it is there already
	main.installs.select(Args.value("--version-dir="))
	main.config.set_value("game", "extra_args", Args.value("--extra="))
	var out := {"line": [], "asked": false}
	main.game.run = func(exe: String, line: PackedStringArray) -> int:
		out["line"] = [exe] + Array(line)
		return -1
	var last: Dictionary = main.saves.latest()
	if Args.value("--play=") != "":
		main.game.play_save(Args.value("--play="))
	elif Args.value("--new=") != "":
		main.game.new_world(Args.value("--new="), "default", "77")
	elif Args.has("--continue") and not last.is_empty():
		main.game.play_save(str(last["path"]))
	var until := Time.get_ticks_msec() + 30000
	await process_frame
	while (main.game.preparing or main.saves.under_way() != "") and Time.get_ticks_msec() < until:
		await process_frame
	for i in 10:
		await process_frame
	out["asked"] = main.dialog_open()
	out["in_place"] = main.game.in_place()
	out["last"] = str(last.get("path", ""))
	out["saves"] = (main.saves.list() as Array).map(func(s: Dictionary) -> Array: return [s["path"], s["source"], s["in_place"]])
	out["words"] = InPlace.copy_words(main, Args.value("--words=")) if Args.value("--words=") != "" else ""
	print("OUT " + JSON.stringify(out))
	quit()
