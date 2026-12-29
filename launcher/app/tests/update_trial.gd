extends Node
## Presses the packed launcher's own "Update launcher" button for launcher/tools/update_trial.py. It comes in by an override.cfg
## that the trial writes beside a trial build (package_launcher.py --trial). The one players get doesn't read such a file.
##   --trial=<file>   {out, url, page, press, kill, bad, keep_ms}: `out` gets a line of JSON for each thing that happened

var _plan := {}
var _main: Node


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--trial="):
			_plan = JSON.parse_string(FileAccess.get_file_as_string(arg.trim_prefix("--trial=")))
	if _plan.is_empty():
		return
	_say("starts")
	if str(_plan["bad"]) == str(ProjectSettings.get_setting("application/config/version")):
		OS.kill(OS.get_process_id())
	_run.call_deferred()


func _say(what: String, more := {}) -> void:
	var line := {"what": what, "version": str(ProjectSettings.get_setting("application/config/version")), "pid": OS.get_process_id(), "exe": OS.get_executable_path()}
	line.merge(more)
	var file := str(_plan["out"])
	var f := FileAccess.open(file, FileAccess.READ_WRITE if FileAccess.file_exists(file) else FileAccess.WRITE)
	f.seek_end()
	f.store_string(JSON.stringify(line) + "\n")
	f.close()


func _run() -> void:
	while get_tree().current_scene == null or str(get_tree().current_scene.get("current_page")) == "":
		await get_tree().process_frame
	_main = get_tree().current_scene
	var part: Object = _main.get("self_update")
	part.set("keep_ms", int(_plan["keep_ms"]))
	part.set("hold_ms", 3000)
	part.set("between", func(what: String) -> void:
		_say("step", {"step": what})
		if what == str(_plan["kill"]):
			OS.kill(OS.get_process_id()))
	_say("opened", {"page": str(_main.get("current_page")), "args": Array(OS.get_cmdline_user_args())})
	var releases: Object = _main.get("releases")
	releases.set("launcher_url", _plan["url"])
	releases.set("launcher_page", _plan["page"])
	await releases.call("_ask_launcher", true)
	var button: Button = _main.get("_newer")
	_say("asked", {"button": button.text if button.visible else ""})
	if DisplayServer.get_name() != "headless":
		return  # a person presses it
	if bool(_plan["press"]) and button.visible:
		button.pressed.emit()
		var since := 0
		while str(part.get("step")) != "":
			since = Time.get_ticks_msec() if since == 0 or str(part.get("step")) != "ready" else since
			if Time.get_ticks_msec() - since > 3000:
				_say("waits")  # for the player: here it shouldn't
				button.pressed.emit()
			await get_tree().process_frame
		await get_tree().create_timer(0.3).timeout
		_say("stays", {"error": str(part.get("error")), "asks": bool(_main.call("dialog_open")), "paused": get_tree().paused})
	else:
		var until := Time.get_ticks_msec() + 20000
		await get_tree().create_timer(1.0).timeout
		while DirAccess.dir_exists_absolute(str(part.call("stage"))) and Time.get_ticks_msec() < until:
			await get_tree().create_timer(0.1).timeout
	_say("ends")
	get_tree().quit()
