extends VBoxContainer
## A screenshot or a recording, as large as there is room for: core/captures.gd's. A recording has a button to play it and
## a slider, and stops by itself when it can't be seen. Everything is read and made smaller on workers. While it plays, a few
## frames are made ready ahead of their time, and those that come too late are left out, so it never falls behind.

const Ui := preload("res://scripts/ui/ui.gd")
const Content := preload("res://scripts/core/content.gd")
const Motion := preload("res://scripts/ui/motion.gd")
const Work := preload("res://scripts/core/work.gd")
const Captures := preload("res://scripts/core/captures.gd")
const Picture := preload("res://scripts/core/picture.gd")
const Recording := preload("res://scripts/core/recording.gd")

const AHEAD := 2  # frames being made at once
const SHAPE := 16.0 / 9.0
const LEAST := 120.0  # px high

var app: Control
var most := 4096.0  # px high: what the page has room for
var playing := false
var shown := -1  # the frame that is on show
var problem := false
var image: Image = null  # what is on show; tests can't read a texture back
var _item := {}
var _film: Recording = null
var _full := Vector2i.ZERO  # its own size, once it was read
var _frame := 0  # the one to show while it doesn't play
var _clock := 0.0  # in frames, while it plays
var _asked := -1  # the last frame a worker was given
var _jobs: Array = []  # [frame, task, [its picture]], in order
var _stop: Array[bool] = [false]  # of those: one that hasn't begun does nothing any more
var _busy := false
var _again := false
var _stage := Button.new()
var _picture := TextureRect.new()
var _mark: Control
var _sorry: Label
var _bar: HBoxContainer
var _play: Button
var _slider := HSlider.new()
var _time: Label


func _init() -> void:
	_stage.theme_type_variation = "CardButton"
	_stage.focus_mode = Control.FOCUS_NONE  # the keyboard has the button under it
	_stage.pressed.connect(toggle)
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_picture.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stage.add_child(_picture)
	_mark = Ui.tile("play")
	_stage.add_child(_mark)
	_mark.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_mark.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_mark.grow_vertical = Control.GROW_DIRECTION_BOTH
	_sorry = Ui.label("This one can't be shown here.\nIt may be damaged, or not finished yet.", Ui.BODY, Ui.MUTED)
	_sorry.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sorry.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_stage.add_child(_sorry)
	_sorry.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_stage)
	_play = Ui.button("Play", toggle)
	_play.custom_minimum_size.x = 76
	_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_slider.accessibility_name = "Where in the recording"
	_slider.value_changed.connect(func(v: float) -> void: seek(int(v)))
	_time = Ui.label("", Ui.SMALL, Ui.MUTED)
	_bar = Ui.row([_play, _slider, _time], 10)
	add_child(_bar)
	resized.connect(fit)
	visibility_changed.connect(func() -> void:
		if not is_visible_in_tree():
			pause())


func _ready() -> void:
	set_process(false)


func _exit_tree() -> void:
	pause()


## `small`: what there is of it already, on show until the large one is ready.
func show_one(item: Dictionary, small: Texture2D) -> void:
	pause()
	_item = item
	_film = null
	_full = Vector2i.ZERO
	_frame = 0
	shown = -1
	problem = false
	_picture.texture = small
	_slider.set_value_no_signal(0)
	_say()
	fit()
	_still()


## The small picture came later than the choice.
func small_picture(texture: Texture2D) -> void:
	if _picture.texture == null:
		_picture.texture = texture
		fit()


func is_film() -> bool:
	return _item.get("kind") == "recording"


## The file on show: of a long recording the part it is at.
func file() -> String:
	if not is_film():
		return str(_item.get("path", ""))
	return _film.file_of(maxi(shown, 0)) if _film != null and _film.count > 0 else str(_item["path"]).path_join(_item["files"][0])


## Until the worker has nothing left to do: tests, and before the files go.
func quiet() -> void:
	while _busy:
		await get_tree().process_frame


func fit() -> void:
	if not is_inside_tree():
		return
	var shape := SHAPE
	if _picture.texture != null:
		shape = clampf(float(_picture.texture.get_width()) / _picture.texture.get_height(), 0.5, 4.0)
	var high := most - (_bar.get_combined_minimum_size().y + get_theme_constant("separation") if _bar.visible else 0.0)
	_stage.custom_minimum_size.y = floorf(clampf(size.x / shape, LEAST, maxf(LEAST, high)))
	var has := _picture.texture
	if has != null and not playing and not _busy and _room().x > has.get_width() + 32 and _room().y > has.get_height() + 32 and has.get_width() < _full.x:
		_still()


## Pixels of the screen there are for it.
func _room() -> Vector2i:
	return Vector2i((Vector2(size.x, maxf(_stage.custom_minimum_size.y, LEAST)) * get_window().content_scale_factor).ceil())


## Shows the screenshot, or frame _frame. One at a time: of what is asked for meanwhile, only the last is done.
func _still() -> void:
	_again = _busy
	if _busy or _item.is_empty() or not is_inside_tree():
		return
	_busy = true
	while true:
		_again = false
		var item := _item
		var film := _film
		var n := _frame
		var room := _room()
		var got: Array = await Content.off_thread(app, func() -> Variant: return _read(item, film, n, room))
		if item == _item and not playing:
			_film = got[0]
			_full = got[2]
			problem = got[1] == null
			if got[1] != null:
				_take(got[1])
			shown = n
			_say()
		if not _again:
			break
	_busy = false
	fit()


static func _read(item: Dictionary, film: Recording, n: int, room: Vector2i) -> Array:
	if item["kind"] == "screenshot":
		return [null, Picture.of_file(item["path"], room), Picture.size_of(item["path"])]
	if film == null:
		film = Captures.open(item)
	return [film, film.frame(n, room), film.pixels]


func _take(img: Image) -> void:
	image = img
	var has := _picture.texture as ImageTexture
	if playing and has != null and has.get_size() == Vector2(img.get_size()) and has.get_format() == img.get_format():
		has.update(img)
	else:
		_picture.texture = ImageTexture.create_from_image(img)


func _say() -> void:
	var there := _film != null and _film.count > 0
	_bar.visible = is_film()
	_play.text = "Pause" if playing else "Play"
	var why := _why_not()
	_play.disabled = not there or why != "" and not playing
	_play.tooltip_text = why
	_mark.visible = is_film() and not playing and not problem and (there or _film == null)
	_sorry.visible = problem
	_picture.visible = not problem
	_stage.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if there else Control.CURSOR_ARROW
	_stage.tooltip_text = "" if not there or playing else why if why != "" else "Play the recording"
	_slider.editable = there
	_slider.max_value = maxi(1, _film.count - 1) if there else 1
	_say_time()


func _say_time() -> void:
	var there := _film != null and _film.count > 0
	_time.text = "%s / %s" % [time_text(maxi(shown, 0) / _film.fps), time_text(_film.seconds())] if there else ""


## "0:07", "1:02:03".
static func time_text(seconds: float) -> String:
	var s := int(seconds)
	return "%d:%02d:%02d" % [s / 3600, s / 60 % 60, s % 60] if s >= 3600 else "%d:%02d" % [s / 60, s % 60]


# --- playing -------------------------------------------------------------------------------------------------------

func toggle() -> void:
	if playing:
		pause()
	else:
		play()


## Nothing in the launcher moves while Zenith runs.
func _why_not() -> String:
	var game: Object = app.get("game") if app != null else null
	return str(game.get("RUNNING")) if game != null and bool(game.call("running")) else ""


## Whether it may go on: not when nobody can see it.
func _may() -> bool:
	return is_visible_in_tree() and _why_not() == "" and (Motion.windowless or get_window().mode != Window.MODE_MINIMIZED) and not bool(app.call("dialog_open"))


func play() -> void:
	if playing or _film == null or _film.count == 0 or not _may():
		return
	playing = true
	problem = false
	_clock = 0.0 if _frame >= _film.count - 1 else float(_frame)
	_asked = int(_clock) - 1
	shown = _asked
	_say()
	set_process(true)


func pause() -> void:
	if not playing:
		return
	playing = false
	set_process(false)
	_drop()
	_frame = maxi(shown, 0)
	_say()
	fit()  # as large as a window that has grown meanwhile


## The frames on their way aren't wanted any more. The files have to be let go of, so it waits for the one being made.
func _drop() -> void:
	_stop[0] = true
	_stop = [false]
	for j: Array in _jobs:
		WorkerThreadPool.wait_for_task_completion(j[1])
	_jobs.clear()


func seek(n: int) -> void:
	if _film == null or _film.count == 0:
		return
	n = clampi(n, 0, _film.count - 1)
	if playing:
		_drop()
		_clock = n
		_asked = n - 1
		shown = _asked
		return
	_frame = n
	_still()


func _process(delta: float) -> void:
	if not _may():
		pause()
		return
	_clock += delta * _film.fps
	var last := _film.count - 1
	var due := mini(int(_clock), last)
	var newest: Array = []
	while not _jobs.is_empty() and int(_jobs[0][0]) <= due and WorkerThreadPool.is_task_completed(_jobs[0][1]):
		newest = _jobs.pop_front()
		WorkerThreadPool.wait_for_task_completion(newest[1])
	if not newest.is_empty():
		shown = newest[0]
		if newest[2][0] != null:  # else a damaged one: the one before it stays
			_take(newest[2][0])
		_slider.set_value_no_signal(shown)
		_say_time()
	while _jobs.size() < AHEAD and _asked < last:
		_asked = maxi(_asked + 1, due)
		if _asked > due + AHEAD:
			_asked -= 1
			break
		_jobs.append(_job(_asked))
	if shown >= last and _jobs.is_empty() and _clock >= _film.count:
		pause()


func _job(n: int) -> Array:
	var film := _film
	var room := _room()
	var stop := _stop
	var out: Array = [null]
	return [n, Work.begin(func() -> void:
		if not stop[0]:
			out[0] = film.frame(n, room)), out]
