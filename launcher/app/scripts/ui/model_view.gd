extends Control
## The 3D picture of a model in the model viewer: a small world of its own with Zenith's Model packs window's light and
## angle (client/scripts/ui/factorio/model_preview.gd). Made when the first model is shown, gone with the viewer.
##
## Drag turns it, the wheel zooms, a double click puts it back. It turns by itself until it is dragged. Nothing is drawn
## unless something in it moved, and nothing moves while the page, the window or its focus is away.

const Ui := preload("res://scripts/ui/ui.gd")
const Loader := preload("res://scripts/core/model_loader.gd")
const Look := preload("res://scripts/ui/model_look.gd")
const Cache := preload("res://scripts/core/model_cache.gd")
const Waiting := preload("res://scripts/ui/waiting.gd")
const Whole := preload("res://scripts/core/model_whole.gd")

const TILT := 40.0
const TILT_MIN := 5.0
const TILT_MAX := 85.0
const START_TURN := 0.5  # radians
const TURN_SPEED := 0.5
const DRAG_DEGREES := 0.4
const ZOOM_STEP := 1.15
const ZOOM_MIN := 0.35
const ZOOM_MAX := 3.0
const FOV := 30.0
const FILL := 0.9
const FRAME := 0.9 / 60.0  # a screen's frames are never quite as long as they should be
## Parts that move by their name (docs/MODEL-PACK-STANDARD.md 8.2): [beginning, axis, turns a second].
const SPINS := [["anim_spin_flywheel_ns", Vector3.FORWARD, 1.6], ["anim_spin_flywheel", Vector3.LEFT, 1.6], ["anim_spin_crank", Vector3.FORWARD, 0.75],
	["anim_spin_drill", Vector3.DOWN, 0.45], ["anim_spin_arms", Vector3.DOWN, 0.3], ["anim_spin_radar", Vector3.DOWN, 0.6],
	["anim_spin_crane", Vector3.DOWN, 0.04], ["anim_spin_gear", Vector3.DOWN, 0.94], ["anim_spin", Vector3.DOWN, 0.5]]

signal shown_model  # one is there, or why it isn't

var app: Node
var standing := false  # it doesn't turn by itself
var busy := false
var problem := ""
var _stage: SubViewport
var _picture: TextureRect
var _camera: Camera3D
var _turntable: Node3D
var _floor: MeshInstance3D
var _sun: DirectionalLight3D
var _waiting: Waiting  # over the model that is there, while the next one is loaded
var _note: Label
var _turn := START_TURN
var _tilt := TILT
var _zoom := 1.0
var _turning := true
var _dragging := false
var _moving := true
var _box := AABB()
var _spins: Array = []  # [node, its own basis, axis, turns a second]
var _player: AnimationPlayer
var _others: Array = []  # more clips, played along with that one
var _others_at := 0.0  # _clock when they last moved
var _clock := 0.0
var _since := 0.0
var _asked := 0
var _cache: Cache
var _on_show: Loader.Loaded  # whose node is on the turntable


func _init() -> void:
	clip_contents = true
	mouse_default_cursor_shape = Control.CURSOR_DRAG
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	custom_minimum_size = Vector2(240, 116)
	var back := ColorRect.new()
	back.color = Look.BACKDROP
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	_note = Ui.label("", Ui.BODY, Ui.MUTED, true)
	_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_note.set_anchors_preset(Control.PRESET_FULL_RECT)
	_note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_note)
	_waiting = Waiting.new("Loading", 40.0)
	_waiting.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_waiting)
	Ui.edge(self)
	resized.connect(_on_resized)
	visibility_changed.connect(func() -> void:
		_draw_again()  # it may have come, or the window changed, while another page was open
		_wake())
	set_process(false)


func _notification(what: int) -> void:
	if what == NOTIFICATION_EXIT_TREE:
		let_go()
	if what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		_wake()


func _make_stage() -> void:
	_stage = SubViewport.new()
	_stage.own_world_3d = true
	_stage.msaa_3d = Viewport.MSAA_4X
	_stage.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_stage)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Look.BACKDROP
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	_camera = Camera3D.new()
	_camera.fov = FOV
	_camera.environment = env
	_stage.add_child(_camera)
	_camera.current = true
	# The only light, and only its shadow is taken from it: the rest of the lighting is in shaders/model.gdshader.
	_sun = DirectionalLight3D.new()
	_stage.add_child(_sun)
	_sun.look_at_from_position(Look.to_sun(), Vector3.ZERO)
	_sun.shadow_enabled = true
	_sun.shadow_bias = 0.05
	_sun.shadow_normal_bias = 1.5
	_sun.shadow_blur = 1.5
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	_sun.directional_shadow_fade_start = 1.0
	_floor = MeshInstance3D.new()
	_floor.mesh = PlaneMesh.new()
	_floor.material_override = Look.floor_material()
	_floor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_stage.add_child(_floor)
	_turntable = Node3D.new()
	_stage.add_child(_turntable)
	_picture = TextureRect.new()
	_picture.texture = _stage.get_texture()
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_picture.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_picture)
	move_child(_note, -1)
	_on_resized()


## Empties the view and says `text` in it.
func say(text: String) -> void:
	_asked += 1
	if _cache != null:
		_cache.drop()
	busy = false
	problem = ""
	_clear()
	_waiting.stop()
	_note.text = text


## Shows what `work` (on a worker) loads: a model_loader.gd Loaded. What was there stays until the new one is in. The same
## `id` stands for the same model, which is kept for the next time.
func show_from(work: Callable, keep_angle := false, id := "") -> void:
	_asked += 1
	var mine := _asked
	busy = true
	problem = ""
	_note.text = ""
	_waiting.words.visible = _on_show == null
	_waiting.start()
	if _cache == null:
		_cache = Cache.new(app.get_tree(), _dress)
	var got: Loader.Loaded = await _cache.ask(id if id != "" else "?%d" % mine, work)
	if mine != _asked:
		return
	_waiting.stop()
	_clear()  # before looking whether it has a node: it may be the one that was shown
	if got == null or got.node == null:
		problem = got.problem if got != null else Loader.BAD
		_note.text = problem
		busy = false
		shown_model.emit()
		return
	if _stage == null:
		_make_stage()
	_note.text = ""
	_box = got.box
	_on_show = got
	var node := got.take()
	_turntable.add_child(node)
	if node is Node3D:
		(node as Node3D).position = -Vector3(_box.get_center().x, 0, _box.get_center().z)
	_find_moving(node)
	if not keep_angle:
		_turn = START_TURN
		_tilt = TILT
		_zoom = 1.0
		_turning = not standing
	_lay_floor()
	busy = false
	_draw_again()
	_wake()
	shown_model.emit()


## `slot`: the picture's name in shaders/model.gdshader, and _crisp when its pixels stay square.
static func _dress(m: ShaderMaterial, slot: String, texture: Texture2D) -> void:
	m.set_shader_parameter(slot, texture)
	match slot:
		"picture_crisp":
			m.set_shader_parameter("crisp", true)
		"rough_picture", "rough_picture_crisp":
			m.set_shader_parameter("rough_pictured", true)
			m.set_shader_parameter("rough_crisp", slot == "rough_picture_crisp")
		"normal_picture":
			m.set_shader_parameter("bumped", true)
		"turret_mask":
			m.set_shader_parameter("turret", 2.0)


## Just under the model, as wide as its shadow may fall.
func _lay_floor() -> void:
	var half := maxf(_box.size.length() * 0.5, 0.03)
	(_floor.mesh as PlaneMesh).size = Vector2.ONE * half * 8.0
	_floor.position.y = minf(_box.position.y, 0.0) - 0.01
	var m := _floor.material_override as ShaderMaterial
	m.set_shader_parameter("fade_from", half * 1.5)
	m.set_shader_parameter("fade_to", half * 4.0)


## Makes these [id, work] ready to be shown, one after the other.
func prepare(list: Array) -> void:
	if _cache != null and not busy:
		_cache.prepare(list)


## Forgets every model but the one on show, and stops loading.
func let_go() -> void:
	_asked += 1
	if _cache != null:
		_cache.clear()


## Takes the model off the turntable, as it was when it came: it may be shown again.
func _clear() -> void:
	for s: Array in _spins:
		(s[0] as Node3D).basis = s[1]
	_spins = []
	if _player != null:
		_player.stop()
	_player = null
	if _on_show != null:
		var node := _turntable.get_child(0)
		_turntable.remove_child(node)
		_on_show.node = node
		_on_show = null
		_cache.returned()
		_draw_again()
	set_process(false)


func _find_moving(node: Node) -> void:
	if node is AnimationPlayer:
		for clip in Whole.clips_together(node as AnimationPlayer):
			_play(node as AnimationPlayer, clip)
	if node is Node3D:
		for s: Array in SPINS:
			if str(node.name).to_lower().begins_with(str(s[0])):
				_spins.append([node, (node as Node3D).basis, s[1], s[2]])
				break
	for c in node.get_children():
		_find_moving(c)


## Has `clip` of `from` play too. Each has a player of its own, as each starts over after its own time.
func _play(from: AnimationPlayer, clip: String) -> void:
	var p := from
	if from.is_playing():
		p = AnimationPlayer.new()
		p.root_node = from.root_node
		for library in from.get_animation_library_list():
			p.add_animation_library(library, from.get_animation_library(library))
		from.get_parent().add_child(p)
	p.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	p.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	p.play(clip)
	if _player != null:
		_others.append(p)
		return
	_player = p
	_others = []
	_others_at = _clock
	_player.mixer_applied.connect(func() -> void:
		var step := _clock - _others_at
		_others_at = _clock
		for o: AnimationPlayer in _others:
			o.advance(step))


func has_moving() -> bool:
	return _player != null or not _spins.is_empty()


## What it shows as a picture, two frames after shown_model; null when nothing is drawn, as without a window.
func still() -> Image:
	return _stage.get_texture().get_image() if _stage != null and _on_show != null and DisplayServer.get_name() != "headless" else null


## For still(): a model as dark as what is behind it can't be made out in a small picture.
func on_lighter() -> void:
	_camera.environment.background_color = Look.LIGHTER
	(_floor.material_override as ShaderMaterial).set_shader_parameter("backdrop", Look.linear(Look.LIGHTER))
	_draw_again()


## Moving parts on or off.
func set_moving(on: bool) -> void:
	_moving = on
	if not on and has_moving():  # back to how it stands
		for s: Array in _spins:
			(s[0] as Node3D).basis = s[1]
		for c in _turntable.get_children():
			if not c.is_queued_for_deletion():
				Whole.rest(c)
		_draw_again()
	_wake()


func _wake() -> void:
	set_process(_box.has_surface() and _turntable != null and _turntable.get_child_count() > 0 and is_visible_in_tree() and _is_live())


func _is_live() -> bool:
	return (_turning or (_moving and has_moving())) and get_window() != null and get_window().has_focus()


func _process(delta: float) -> void:
	if not _is_live() or not is_visible_in_tree():
		set_process(false)
		return
	_since += delta
	if _since < FRAME:
		return
	var step := minf(_since, 0.1)
	_since = 0.0
	if _turning and not _dragging:
		_turn += TURN_SPEED * step
	if _moving:
		_clock += step
		for s: Array in _spins:
			(s[0] as Node3D).basis = (s[1] as Basis) * Basis(s[2], fposmod(_clock * float(s[3]), 1.0) * TAU)
		if _player != null:
			_player.advance(step)
	_draw_again()


## One picture of the stage as it is now.
func _draw_again() -> void:
	if _stage == null or not is_visible_in_tree():
		return
	_turntable.rotation.y = _turn
	var tall := maxf(_box.size.length() * 0.5, 0.03)
	var aspect := clampf(size.x / maxf(size.y, 1.0), 0.2, 1.0)
	var away := tall / sin(deg_to_rad(FOV) * 0.5) / FILL / aspect / _zoom * 0.86
	var middle := Vector3(0, _box.get_center().y, 0)
	var from := Vector3(0, sin(deg_to_rad(_tilt)), cos(deg_to_rad(_tilt)))
	_camera.near = maxf(away * 0.02, 0.001)
	_camera.far = away * 6.0
	_sun.directional_shadow_max_distance = away + tall * 3.0
	_camera.look_at_from_position(middle + from * away, middle)
	_stage.render_target_update_mode = SubViewport.UPDATE_ONCE


func _on_resized() -> void:
	if _stage == null or size.x < 2.0 or size.y < 2.0:
		return
	var scale_now := get_viewport().get_screen_transform().get_scale().x if is_inside_tree() else 1.0
	_stage.size = Vector2i((size * clampf(scale_now, 1.0, 3.0)).round())
	_draw_again()


func _gui_input(event: InputEvent) -> void:
	if _turntable == null or _turntable.get_child_count() == 0:
		return
	if event is InputEventMouseButton:
		var b := event as InputEventMouseButton
		if b.button_index == MOUSE_BUTTON_LEFT:
			if b.double_click:
				reset()
			_dragging = b.pressed and not b.double_click
			accept_event()
		elif b.pressed and b.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_zoom = clampf(_zoom * (ZOOM_STEP if b.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / ZOOM_STEP), ZOOM_MIN, ZOOM_MAX)
			_draw_again()
			accept_event()
	elif event is InputEventMouseMotion and _dragging:
		var by := (event as InputEventMouseMotion).relative * DRAG_DEGREES
		_turning = false
		_turn += deg_to_rad(by.x)
		_tilt = clampf(_tilt + by.y, TILT_MIN, TILT_MAX)
		_draw_again()
		accept_event()


func reset() -> void:
	_turn = START_TURN
	_tilt = TILT
	_zoom = 1.0
	_turning = true
	_draw_again()
	_wake()
