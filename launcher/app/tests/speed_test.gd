extends SceneTree
## Going through models quickly (scripts/core/model_cache.gd with ui/model_view.gd): what is loaded, what is kept and what
## is dropped, counted rather than timed. The models and pictures are made here.
##   -s res://tests/speed_test.gd      (launcher/tools/check.py runs it)

const Ui := preload("res://scripts/ui/ui.gd")
const Loader := preload("res://scripts/core/model_loader.gd")
const Cache := preload("res://scripts/core/model_cache.gd")
const View := preload("res://scripts/ui/model_view.gd")


## Stands for a pack: counts what is read of it.
class Shelf extends RefCounted:
	var read: Array = []  # on workers
	var wait := 0  # milliseconds a file takes
	var held := false  # a file takes until this is false
	var pictures := {}  # model -> its pictures' bytes
	var materials := {}
	var lock := Mutex.new()

	func work(name: String) -> Callable:
		return _load.bind(name)

	func _load(name: String) -> Loader.Loaded:
		lock.lock()
		read.append(name)
		lock.unlock()
		OS.delay_msec(wait)
		while held:
			OS.delay_msec(5)
		var out := Loader.Loaded.new()
		if name == "none":
			out.problem = Loader.BAD
			return out
		var top := Node3D.new()
		var mesh := MeshInstance3D.new()
		mesh.name = "anim_spin_part"
		mesh.mesh = BoxMesh.new()
		top.add_child(mesh)
		out.node = top
		out.box = AABB(Vector3.ZERO, Vector3.ONE)
		var m := ShaderMaterial.new()
		lock.lock()
		materials[name] = m
		lock.unlock()
		for bytes: PackedByteArray in pictures.get(name, []):
			out.pictures.append([bytes, [[m, "picture"]]])
		return out


var passed := 0
var failed := 0
var shelf: Shelf


func _initialize() -> void:
	root.theme = Ui.theme()
	await once()
	await limited()
	await quick()
	await beside()
	await promoted()
	await damaged()
	await shown_again()
	await closed()
	await stuck()
	await at_once()
	sizes()
	rows()
	print("%d passed, %d failed" % [passed, failed])
	# Ends while one is being loaded, as when the launcher is closed: check.py fails on any error that causes.
	shelf.wait = 100
	var c := _cache()
	c.ask("last", shelf.work("a"))
	await process_frame
	quit(1 if failed > 0 else 0)


func same(what: String, got: Variant, want: Variant) -> void:
	if got == want:
		passed += 1
	else:
		failed += 1
		print("FAIL  %s   got %s, not %s" % [what, got, want])


func _png(color: Color, side := 64) -> PackedByteArray:
	var img := Image.create(side, side, false, Image.FORMAT_RGBA8)
	img.fill(color)
	return img.save_png_to_buffer()


## Models a to j with a picture of their own each and one they all have.
func _cache() -> Cache:
	var wait := shelf.wait if shelf != null else 0
	shelf = Shelf.new()
	shelf.wait = wait
	var every := _png(Color.RED)
	for i in 10:
		shelf.pictures["abcdefghij"[i]] = [every, _png(Color(0, i / 10.0, 1))]
	return Cache.new(self, View._dress)


func _view() -> View:
	_cache()
	var v := View.new()
	v.app = root
	v.size = Vector2(300, 200)
	root.add_child(v)
	return v


func until(ready: Callable) -> void:
	var end := Time.get_ticks_msec() + 30000  # (only so that a hang ends: a busy PC took over 5 s)
	while not ready.call():
		if Time.get_ticks_msec() > end:
			same("it comes to an end", false, true)
			return
		await process_frame


func once() -> void:
	var c := _cache()
	await c.ask("a", shelf.work("a"))
	same("a model's pictures are unpacked", c.unpacked, 2)
	await c.ask("b", shelf.work("b"))
	same("one that two models have only once", c.unpacked, 3)
	same("and both have the same", shelf.materials["a"].get_shader_parameter("picture") != null and shelf.materials["b"].get_shader_parameter("picture") != null, true)
	var again: Loader.Loaded = await c.ask("a", shelf.work("a"))
	same("going back reads and unpacks nothing", [shelf.read, c.unpacked, again.node != null], [["a", "b"], 3, true])
	shelf.pictures["twice"] = [_png(Color.WHITE), _png(Color.WHITE)]
	await c.ask("twice", shelf.work("twice"))
	same("nor is one a model has twice", c.unpacked, 4)


func limited() -> void:
	var c := _cache()
	c.limit = 64 * 64 * 16 / 3 * 4  # the common picture and three others
	for name in "abc":
		await c.ask(name, shelf.work(name))
	await c.ask("a", shelf.work("a"))
	for name in "de":
		await c.ask(name, shelf.work(name))
		same("the limit holds", c.total <= c.limit, true)
	same("the oldest go first", Array("abcde".split("")).map(func(n: String) -> bool: return c.has(n)),
		[true, false, false, true, true])
	same("with their pictures", c._pictures.size(), 4)
	c.limit = 0
	var d: Loader.Loaded = await c.ask("f", shelf.work("f"))
	same("one over the limit is there all the same", d != null and d.node != null, true)
	c.returned()
	same("and isn't kept", [c.total, c.has("f")], [0, false])


func quick() -> void:
	shelf.wait = 20
	var v := _view()
	for name in "abcdefghij":
		v.show_from(shelf.work(name), false, name)
	await until(func() -> bool: return not v.busy)
	same("ten quick picks end on the last", [v._on_show != null, v.problem, v._cache.has("j")], [true, "", true])
	await until(func() -> bool: return v._cache._loading == 0)
	same("those between aren't read", shelf.read.size() <= Cache.LOADS + 1, true)
	same("nor unpacked", v._cache.unpacked, 2)
	v.free()
	shelf.wait = 0


func beside() -> void:
	var c := _cache()
	await c.ask("a", shelf.work("a"))
	c.prepare([["b", shelf.work("b")], ["none", shelf.work("none")], ["c", shelf.work("c")]])
	await until(func() -> bool: return not c.is_busy())
	same("the neighbours are made ready, one after the other", [shelf.read, c.unpacked, c.has("b"), c.has("c")], [["a", "b", "none", "c"], 4, true, true])
	await c.ask("b", shelf.work("b"))
	same("and there at once then", shelf.read.size(), 4)
	shelf.wait = 30
	c.prepare([["d", shelf.work("d")], ["e", shelf.work("e")]])
	await process_frame
	await c.ask("f", shelf.work("f"))
	await until(func() -> bool: return not c.is_busy())
	same("a pick drops them", [c.has("d"), c.has("e"), c.has("f"), c.unpacked], [false, false, true, 5])
	shelf.wait = 0


func promoted() -> void:
	shelf.wait = 30
	var c := _cache()
	c.prepare([["a", shelf.work("a")]])
	await process_frame
	var got: Loader.Loaded = await c.ask("a", shelf.work("a"))
	same("picking the one being made ready doesn't start it again", [got.node != null, shelf.read], [true, ["a"]])
	shelf.wait = 0


func damaged() -> void:
	var c := _cache()
	var cut := _png(Color.GREEN).slice(0, 60)
	shelf.pictures["cut"] = [PackedByteArray(), "no picture at all, but long enough to look like one".to_utf8_buffer(), _png(Color.GREEN)]
	var got: Loader.Loaded = await c.ask("cut", shelf.work("cut"))
	same("a model with damaged pictures is shown", got != null and got.node != null, true)
	same("with the ones that can be read", shelf.materials["cut"].get_shader_parameter("picture") != null, true)
	same("a cut one isn't taken for the whole", hash(cut) == hash(_png(Color.GREEN)), false)
	got = await c.ask("none", shelf.work("none"))
	same("a damaged model says so", [got.node, got.problem, c.has("none")], [null, Loader.BAD, false])


func shown_again() -> void:
	var v := _view()
	await v.show_from(shelf.work("a"), false, "a")
	var node := v._turntable.get_child(0)
	(node.get_child(0) as Node3D).rotate_y(1.0)
	await v.show_from(shelf.work("b"), false, "b")
	same("one at a time on the turntable", [v._turntable.get_child_count(), node.get_parent() == null], [1, true])
	await v.show_from(shelf.work("a"), false, "a")
	same("the same model comes back as it was", [v._turntable.get_child(0) == node, (node.get_child(0) as Node3D).basis, v._spins.size()], [true, Basis.IDENTITY, 1])
	await v.show_from(shelf.work("a"), false, "a")
	same("also when it is the one on show", [v._turntable.get_child_count(), v.problem], [1, ""])
	v.let_go()
	same("letting go leaves it on show", [v._turntable.get_child_count(), v._cache.total], [1, 0])
	v.say("x")
	same("an empty view", v._turntable.get_child_count(), 0)
	v.free()


func closed() -> void:
	var v := _view()
	var nodes := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	for name in "abc":
		await v.show_from(shelf.work(name), false, name)
	shelf.wait = 30
	v.prepare([["d", shelf.work("d")], ["e", shelf.work("e")]])
	await process_frame
	var kept: WeakRef = weakref(v._cache)
	var textures: Array = v._cache._pictures.values().map(func(p: Dictionary) -> WeakRef: return weakref(p["texture"]))
	shelf.materials = {}
	v.queue_free()
	await until(func() -> bool: return kept.get_ref() == null)
	same("closing lets go of every picture", textures.filter(func(w: WeakRef) -> bool: return w.get_ref() != null).size(), 0)
	same("and of every model", [int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)), int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)) < nodes], [0, true])
	same("nothing more is read after it", shelf.read, ["a", "b", "c", "d"])
	shelf.wait = 0


## One in fifty or so is done before the cache has noted that it began: an error then, which check.py fails on.
func at_once() -> void:
	var c := _cache()
	var there := 0
	for i in 1000:
		there += int(await c.ask("small%d" % i, func() -> Variant: return Loader.Loaded.new()) != null)
	same("models that are there at once are shown", there, 1000)


## Closing while a file is read that takes too long: the program ends without it.
func stuck() -> void:
	var c := _cache()
	shelf.held = true  # (not a time: a frame of a busy PC can be longer than any)
	var ended := [0]
	c.patience = 50
	c.end_now = func() -> void: ended[0] += 1
	c.ask("a", shelf.work("a"))
	await process_frame
	var at := Time.get_ticks_msec()
	c._on_quit()
	same("closing doesn't wait for ever", [ended[0], c.is_busy(), Time.get_ticks_msec() - at < 5000], [1, true, true])
	shelf.held = false
	await until(func() -> bool: return not c.is_busy())
	c._on_quit()
	same("nor ends it when nothing is left", ended[0], 1)
	shelf.wait = 0


func rows() -> void:
	var page: Control = (load("res://scripts/pages/model_viewer.gd") as GDScript).new()
	page.set("_keys", ["a", "b", "c"])
	page.set("_rows", {"a": 0, "b": 1, "c": 2})
	same("the rows beside one, the next first", ["a", "b", "c", "gone"].map(func(k: String) -> Array: return page.call("beside", k)), [["b"], ["c", "a"], ["b"], []])
	page.free()


func sizes() -> void:
	same("a large picture is made smaller", Loader.decode(_png(Color.RED, 2048)).get_size(), Vector2i(1024, 1024))
	same("one a little too large too", Loader.decode(_png(Color.RED, 1080)).get_size(), Vector2i(1024, 1024))
	same("and a small one isn't changed", Loader.decode(_png(Color.RED, 64)).get_size(), Vector2i(64, 64))
	same("gloss needs less", [Loader.side_for([[null, "rough_picture"], [null, "shade_picture"]]), Loader.side_for([[null, "rough_picture"], [null, "picture"]]),
		Loader.side_for([[null, "normal_picture"]])], [512, 1024, 1024])
