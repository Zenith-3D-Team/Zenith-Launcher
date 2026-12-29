extends SceneTree
## The model viewer (scripts/core/pck.gd, model_*.gd, factorio_pictures.gd, ui/model_*.gd, pages/model_viewer.gd) with
## packs, a Zenith.pck and a bit of Factorio made here. Everything is written under --scratch=:
##   -s res://tests/models_test.gd -- --scratch=<dir> --zenith-user-dir=<dir>/zenith --config=<dir>/launcher.cfg --cache-dir=<dir>/cache
## (launcher/tools/check.py gives all of them).

const Ui := preload("res://scripts/ui/ui.gd")
const Args := preload("res://scripts/core/args.gd")
const Paths := preload("res://scripts/core/paths.gd")
const ZenithSettings := preload("res://scripts/core/zenith_settings.gd")
const Content := preload("res://scripts/core/content.gd")
const Packs := preload("res://scripts/core/packs.gd")
const Pck := preload("res://scripts/core/pck.gd")
const Names := preload("res://scripts/core/model_names.gd")
const Look := preload("res://scripts/ui/model_look.gd")
const Catalog := preload("res://scripts/core/model_catalog.gd")
const Choices := preload("res://scripts/core/model_choices.gd")
const Loader := preload("res://scripts/core/model_loader.gd")
const PacksPage := preload("res://scripts/pages/packs.gd")

const BUILTIN := "assets/models/packs/"


class Installs extends RefCounted:
	signal changed
	var now := {}

	func current() -> Dictionary:
		return now


class Factorio extends RefCounted:
	signal changed
	var data := ""

	func data_dir() -> String:
		return data


class App extends Control:
	var zenith: Object
	var installs: Object
	var factorio: Object
	var game: Object
	var catalog: Object
	var packs: Object
	var said: Array[String] = []

	func toast(text: String, _kind := "") -> void:
		said.append(text)

	func confirm(_heading: String, _text: String, _yes := "", _kind := "", _no := "") -> bool:
		await get_tree().process_frame
		return true


var passed := 0
var failed := 0
var dir := ""
var version := ""
var app: App
var zenith: ZenithSettings
var packs: Packs
var glb := PackedByteArray()


func _initialize() -> void:
	dir = Args.value("--scratch=")
	if dir == "" or Args.value("--zenith-user-dir=") == "":
		push_error("give --scratch and --zenith-user-dir")
		quit(1)
		return
	version = dir.path_join("versions/0.3.4")
	glb = _made_model()
	_fill()
	root.theme = Ui.theme()  # makes the fonts the pages use
	app = App.new()
	root.add_child(app)
	zenith = ZenithSettings.new(dir.path_join("settings.cfg"))
	app.zenith = zenith
	app.installs = Installs.new()
	app.installs.now = {"version": "0.3.4", "dir": version}
	app.factorio = Factorio.new()
	app.factorio.data = dir.path_join("factorio/data")
	packs = Packs.new()
	app.add_child(packs)
	app.packs = packs
	packs.setup(app)
	links()
	pck_files()
	names()
	client_tables()
	var c := contents()
	in_use(c)
	changes(c)
	models(c)
	await viewer()
	await groups()
	await pictures()
	hostile()  # after the viewer's test, which looks whether its scripts were loaded
	app.queue_free()
	await process_frame
	await process_frame
	same("nothing is left over", int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)), 0)
	print("%d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func check(what: String, ok: bool, got: Variant = "") -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		print("FAIL  %s   %s" % [what, got])


func same(what: String, got: Variant, want: Variant) -> void:
	check(what, got == want, "got %s, not %s" % [got, want])


# --- what is made -----------------------------------------------------------------------------------------------------

func _made_model() -> PackedByteArray:
	var top := Node3D.new()
	var mesh := MeshInstance3D.new()
	mesh.name = "anim_spin_rotor"
	mesh.mesh = BoxMesh.new()
	mesh.mesh.surface_set_material(0, StandardMaterial3D.new())
	top.add_child(mesh)
	mesh.owner = top
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	doc.append_from_scene(top, state)
	var out := doc.generate_buffer(state)
	top.free()
	return out


func _write(path: String, bytes: PackedByteArray) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()


func _png(color: Color, wide := 8, high := 8) -> PackedByteArray:
	var img := Image.create(wide, high, false, Image.FORMAT_RGBA8)
	img.fill(color)
	return img.save_png_to_buffer()


func _zip(path: String, files: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var z := ZIPPacker.new()
	z.open(path)
	for name: String in files:
		z.start_file(name)
		z.write_file(files[name] if files[name] is PackedByteArray else str(files[name]).to_utf8_buffer())
		z.close_file()
	z.close()


## A pack as Godot 4.8 writes it: the list at the end.
func _pck(files: Dictionary) -> PackedByteArray:
	var s := StreamPeerBuffer.new()
	s.put_data("GDPC".to_utf8_buffer())
	for n in [4, 4, 8, 0, 2]:
		s.put_u32(n)
	s.put_u64(112)
	s.put_u64(0)
	for i in 72:
		s.put_u8(0)
	var places := {}
	for name: String in files:
		var b: PackedByteArray = files[name] if files[name] is PackedByteArray else str(files[name]).to_utf8_buffer()
		places[name] = [s.get_position() - 112, b.size()]
		s.put_data(b)
	var list := s.get_position()
	s.put_u32(files.size())
	for name: String in files:
		var n := name.to_utf8_buffer()
		while n.size() % 4 != 0:
			n.append(0)
		s.put_u32(n.size())
		s.put_data(n)
		s.put_u64(places[name][0])
		s.put_u64(places[name][1])
		for i in 20:
			s.put_u8(0)
	s.seek(32)
	s.put_u64(list)
	return s.data_array


## A picture as Godot keeps an imported one.
func _ctex(img: Image) -> PackedByteArray:
	var s := StreamPeerBuffer.new()
	s.put_data("GST2".to_utf8_buffer())
	for n in [1, img.get_width(), img.get_height(), 0, 0, 0, 0, 0, 2]:
		s.put_u32(n)
	s.put_u16(img.get_width())
	s.put_u16(img.get_height())
	s.put_u32(0)
	s.put_u32(5)
	var webp := img.save_webp_to_buffer()
	s.put_u32(webp.size())
	s.put_data(webp)
	return s.data_array


func _fill() -> void:
	var icon := func(file: String) -> Array: return [["base/graphics/icons/%s.png" % file, 64, null, null, null]]
	var own := {
		"data/icons.json": JSON.stringify({"item": {"lab": icon.call("lab"), "gear": icon.call("gear")},
			"entity": {"lab": icon.call("lab"), "assembling-machine-1": icon.call("lab"), "assembling-machine-2": icon.call("lab")},
			"fluid": {"water": icon.call("water")}, "recipe": {"thing-7": icon.call("lab")}, "technology": {}}),
		"data/sprite_projection.json": JSON.stringify({"lab": {"cells": []}, "sign": {"cells": []}, "tank": {"mode": "rotation"}}),
		"data/decoratives.json": JSON.stringify({"weed": {"pics": [["base/graphics/weed.png", 2, 0, 4, 4]]}}),
		BUILTIN + "fue5/pack.json": JSON.stringify({"name": "FUE5", "shading": "pbr", "shading_models": {"pipe*": "factorio"}}),
		BUILTIN + "wube3dp/pack.json": "{}",
		BUILTIN + "placeholders/pack.json": JSON.stringify({"credit": "Zenith"}),
		BUILTIN + "placeholders/tiles/grass-1.png.import": "[remap]\npath=\"res://.godot/imported/g.ctex\"\n",
		".godot/imported/g.ctex": _ctex(Image.create(8, 8, false, Image.FORMAT_RGBA8)),
		"project.binary": "x",
	}
	for f in ["fue5/lab", "fue5/pumpjack", "fue5/transport-belt", "fue5/pipe-cross", "wube3dp/lab", "wube3dp/wooden-chest", "wube3dp/pipe-cross",
			"placeholders/lab", "placeholders/pumpjack", "placeholders/wooden-chest", "placeholders/assembling-machine-1", "placeholders/assembling-machine-2",
			"placeholders/big-biter", "placeholders/big-biter-attack", "placeholders/iron-ore-rich", "placeholders/iron-ore-sparse", "placeholders/pipe-cross",
			"placeholders/rocket-silo", "placeholders/items/gear", "fue5/rocket-silo"]:
		own[BUILTIN + str(f) + ".glb"] = glb
	_write(version.path_join("Zenith.pck"), _pck(own))
	_zip(version.path_join("models/Zenith.zip"), {"pack.json": JSON.stringify({"name": "Zenith", "author": "Vasillo", "shading": "pbr",
		"aliases": {"my-lab": "lab"}, "tiles": {"grass*": {"count": 2}}, "decoratives": {"weed": {"hide": true}, "moss*": {"hide": true}}}),
		"my-lab.glb": glb, "deep/down/rock-1.glb": glb, "rock-1.gltf": "x", "rock-2.glb": glb, "rock-3.glb": "not a model", "assembling-machine-2.glb": glb,
		"items/gear-1.glb": glb, "items/gear-2.glb": glb, ".hidden/bad.glb": glb, "icons/gear.png": _png(Color.RED, 12, 8), "icons/fluid/water.png": _png(Color.BLUE),
		"icons/signal/x.png": _png(Color.BLUE), "tiles/grass-1.png": _png(Color.GREEN, 16, 8), "tiles/grass-1-normal.png": _png(Color.BLUE), "tiles/sand/2.png": _png(Color.RED),
		"tiles/sand/10.png": _png(Color.RED), "tiles/only-normal.png": _png(Color.RED), "decoratives/moss-1.png": _png(Color.GREEN),
		"decoratives/moss-2.glb": glb, "transport-belt-curve-left.glb": glb, "transport-belt.glb": glb, "transport-belt-start.glb": glb})
	_write(version.path_join("models/mine/Inner/decoratives/weed.png"), _png(Color.GREEN))
	_write(version.path_join("models/mine/Inner/pumpjack.glb"), glb)
	_write(version.path_join("models/mine/Inner/pack.json"), '{"name": "Mine", "homepage": "https://example.com/mine"}'.to_utf8_buffer())
	_write(version.path_join("models/loose-one.glb"), glb)
	_write(version.path_join("models/items/loose-item.glb"), glb)
	_write(version.path_join("BUILD.json"), '{"version": "0.3.4"}'.to_utf8_buffer())
	var data := dir.path_join("factorio/data/base")
	for f in ["lab", "gear", "water"]:
		_write(data.path_join("graphics/icons/%s.png" % f), _png(Color.WHITE, 120, 64))
	_write(data.path_join("graphics/weed.png"), _png(Color.GREEN, 16, 16))
	_write(data.path_join("graphics/grass.png"), _png(Color.GREEN, 1024, 576))
	_write(data.path_join("prototypes/tile/tiles.lua"), "{\n  name = \"grass-1\",\n  variants = tile_variations_template(\n \"__base__/graphics/grass.png\", {})\n},\n".to_utf8_buffer())
	_write(data.path_join("locale/en/base.cfg"), "[entity-name]\nlab=Lab\nwooden-chest=Wooden chest\n[item-name]\ngear=Iron gear\n[tile-name]\ngrass-1=Grass\n[entity-description]\nlab=no\n".to_utf8_buffer())


func _built() -> Catalog:
	var c := Catalog.new()
	c.build(packs.list(), str(app.installs.now["dir"]), str(app.factorio.data))
	return c


# --- the parts --------------------------------------------------------------------------------------------------------

func links() -> void:
	for good: String in ["https://www.patreon.com/cw/Vasillo", "https://example.com", "https://discord.gg/x?y=1"]:
		same("a link that is one", Packs.web_link(good), good)
	for bad: Variant in ["http://example.com", "javascript:alert(1)", "file:///c:/x", "https://exa mple.com", "https://example.com/\nx", "https://", "https:///x", "https://user@example.com/", "https://example.com/\n",
			"HTTPS://example.com", "https://example.com/" + "x".repeat(2048), 7, null, {}, "https://example.com/\u00a0", "https://example.com/\u007f", "https://example.com/\u202egro"]:
		same("not a link: %s" % str(bad).left(40), Packs.web_link(bad), "")
	same("the sites by name", ["https://www.patreon.com/x", "https://github.com/x", "https://www.printables.com", "https://ko-fi.com/a", "https://www.youtube.com/@a",
		"https://discord.gg/x", "https://www.factorio.com/", "https://www.my-site.org/x"].map(Packs.link_name),
		["Patreon", "GitHub", "Printables", "Ko-fi", "YouTube", "Discord", "Factorio", "my-site.org"])
	same("a long host shows its end", Packs.link_name("https://github.com." + "a".repeat(60) + ".example.com/"), "\u2026" + "a".repeat(17) + ".example.com")
	same("one that hides where it goes", Packs.link_name("https://github.com@evil.example/x"), "evil.example")
	same("and with a backslash", Packs.link_name("https://evil.example\\.github.com"), "evil.example")
	var by := {}
	for p: Dictionary in packs.list():
		by[str(p["id"])] = str(p["homepage"])
	same("the packs without one have the table's", [by["builtin:fue5"], by["zip:Zenith.zip"], by["loose"]], ["https://github.com/FUE5BASE/FUE5", "https://www.patreon.com/cw/Vasillo", ""])
	same("a pack's own", by["dir:mine"], "https://example.com/mine")
	var own := {"id": "zip:Zenith.zip", "homepage": "https://a.example"}
	Packs._take_info(own, {"homepage": "http://b.example"})
	same("a refused one changes nothing", own["homepage"], "https://a.example")
	Packs._take_info(own, {"homepage": "https://b.example"})
	same("a pack's own wins over the table", own["homepage"], "https://b.example")
	for id: String in Packs.HOMEPAGES:
		same("the table's link for %s" % id, Packs.web_link(Packs.HOMEPAGES[id]), Packs.HOMEPAGES[id])


func pck_files() -> void:
	var good := _pck({"a/b.txt": "hello", "res://c.txt": "there"})
	var at := dir.path_join("x.pck")
	_write(at, good)
	var p := Pck.new()
	check("a pack opens", p.open(at), p.problem)
	same("its files", [p.read("a/b.txt").get_string_from_utf8(), p.read("c.txt").get_string_from_utf8(), p.read("none").size()], ["hello", "there", 0])
	same("too large to read", p.read("a/b.txt", 3).size(), 0)
	same("under a folder", p.under("a/"), PackedStringArray(["b.txt"]))
	var list := good.decode_u64(32)
	var bad := {"empty": PackedByteArray(), "cut": good.slice(0, good.size() - 10), "not one": "x".repeat(300).to_utf8_buffer(),
		"half": good.slice(0, 60)}
	for change: Array in [["a count of billions", list, 0xFFFFFFFF], ["a path of gigabytes", list + 4, 0x7FFFFFFF], ["a newer format", 4, 9], ["encrypted", 20, 1],
			["a list past the end", 32, 0x7FFFFFFF], ["a file past the end", list + 24, 0x7FFFFFFF], ["a file with a negative place", list + 20, 0xFFFFFFFF]]:
		var b := good.duplicate()
		b.encode_u32(int(change[1]), int(change[2]))
		if str(change[0]).contains("negative"):
			b.encode_u32(int(change[1]) + 4 - 4, 0xFFFFFFFF)
		bad[change[0]] = b
	for what: String in bad:
		_write(at, bad[what])
		check("a damaged pack: " + what, not p.open(at) and p.problem != "" and p.files.is_empty(), p.problem)
	seed(7)
	for i in 400:  # any byte of the head or the list wrong: read or refused, never worse
		var b := good.duplicate()
		var where := randi() % 112 if i % 2 == 0 else list + randi() % (b.size() - list)
		b[where] = randi() % 128  # still a text: Godot prints a line for each that isn't
		_write(at, b)
		if p.open(at):
			for f: String in p.files:
				p.read(f)
	check("damaged at random", true)
	var z := dir.path_join("cut.zip")
	_zip(z, {"a.glb": "x", "b.glb": "yy"})
	same("a zip's sizes", Catalog.zip_sizes(z), {"a.glb": 1, "b.glb": 2})
	var bytes := FileAccess.get_file_as_bytes(z)
	_write(z, bytes.slice(0, bytes.size() - 30))
	same("a cut zip has none", Catalog.zip_sizes(z), {})


func names() -> void:
	var n := Names.new()
	for x in ["inserter", "transport-belt", "stone-wall", "stone-wall-es", "assembling-machine-2", "rock-big", "tree-01", "big-biter", "rail"]:
		n.names[x] = true
	n.numbered = {"assembling-machine-2": true, "assembling-machine-1": true, "atomic-bomb-1": true}
	for pair: Array in [["inserter-east", "inserter"], ["transport-belt-curve-left", "transport-belt"], ["stone-wall-es-fill", "stone-wall"], ["big-biter-corpse-2", "big-biter"],
			["inserter-arm-basic-upper", "inserter"], ["Assembling-Machine-2", "assembling-machine-2"], ["rock-big-3", "rock-big"], ["underground-belt-input", "underground-belt"],
			["demolisher-head", "demolisher"], ["rocket-silo-rocket", "rocket-silo"], ["unknown-east", "unknown-east"], ["tree-01", "tree"]]:
		same("the family of " + str(pair[0]), n.family(pair[0]), pair[1])
	same("variants go on past a gap", n.variants_in({"a": 1, "a-1": 1, "a-2": 1, "a-4": 1}, "a"), ["a", "a-1", "a-2", "a-4"])
	same("a numbered prototype is no variant", n.variants_in({"assembling-machine": 1, "assembling-machine-1": 1}, "assembling-machine"), ["assembling-machine"])
	same("shapes in the picker", Names.picker_variants("pipe", ["pipe", "pipe-cross", "pipe-t-up", "pipe-t-down"]), ["pipe", "pipe-t-up", "pipe-cross"])
	same("a belt's ends aren't", Names.picker_variants("transport-belt", ["transport-belt", "transport-belt-end"]), ["transport-belt"])
	same("their labels", [Names.variant_label("pipe", "pipe-t-up"), Names.variant_label("stone-wall", "stone-wall-ne"), Names.variant_label("rail", "rail-ne"),
		Names.variant_label("drill", "drill-east-wet"), Names.variant_label("lab", "lab"), Names.variant_label("underground-belt", "underground-belt-input")],
		["T", "Corner", "Ne", "East wet", "Main model", "Entrance"])
	# The packs' own names, when this runs in the repository.
	var source := ProjectSettings.globalize_path("res://").path_join("../../tools/models/pack_entities.json").simplify_path()
	if FileAccess.file_exists(source):
		var limits: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string(source)) as Dictionary)["limits"]
		var real := Names.new()
		for x: String in limits:
			real.names[x] = true
		for x in ["assembling-machine-1", "assembling-machine-2", "assembling-machine-3", "crash-site-chest-1", "crash-site-chest-2"]:
			real.numbered[x] = true
		var wrong: Array = []
		for x: String in limits:
			if limits[x].has("base") and not x.begins_with("cliff-") and real.family(x) != real.family(limits[x]["base"]) and Names.tier_base(x).is_empty():
				wrong.append(x)
		same("the standard's pieces belong to what they are pieces of", wrong, [])


## The lists taken over from the client are still the client's.
func client_tables() -> void:
	var client := ProjectSettings.globalize_path("res://").path_join("../../client/scripts").simplify_path()
	if not DirAccess.dir_exists_absolute(client):
		return
	var own := FileAccess.get_file_as_string(client.path_join("world/model_packs.gd"))
	var library := FileAccess.get_file_as_string(client.path_join("world/model_library.gd"))
	var creatures := FileAccess.get_file_as_string(client.path_join("world/creature_models.gd"))
	var settings := FileAccess.get_file_as_string(client.path_join("menu/settings.gd"))
	same("the endings", _const(own, "SUFFIXES"), Names.SUFFIXES)
	same("the endings that always go", _const(own, "ALWAYS_SUFFIXES"), Names.ALWAYS_SUFFIXES)
	same("the families by beginning", _const(own, "PREFIX_FAMILIES"), Names.PREFIX_FAMILIES)
	same("the parts' families", _const(own, "PART_FAMILIES"), Names.PART_FAMILIES)
	same("the choices without saved ones", _const(settings, "DEFAULT_MODEL_CHOICES"), Choices.DEFAULT_CHOICES)
	same("Zenith's own before the others", (_const(own, "PREFERRED_PLACEHOLDERS") as Dictionary).keys() + (_const(own, "PREFERRED_LOGISTIC_CHESTS") as Dictionary).keys(), Choices.PREFERRED)
	same("and since the newest version", (_const(own, "PREFERRED_ROCKET_MODELS") as Dictionary).keys(), Choices.PREFERRED_SINCE)
	same("and before Wube's", (_const(own, "PREFERRED_OVER_WUBE3DP") as Dictionary).keys(), Choices.OVER_WUBE)
	var tiers := {}
	tiers.merge(_const(library, "TIER_TINTS"))
	tiers.merge(_const(library, "WHOLE_TINTS"))
	same("the tiers drawn with another's model", tiers, Names.TIERS)
	var alias: Dictionary = _const(creatures, "ALIASES")
	var bases := {}
	for name: String in alias:
		if str(alias[name][0]) != name and not name.ends_with("-corpse"):
			bases[name] = alias[name][0]
	same("the creatures drawn with another's", bases, Names.CREATURES)


## A constant's value out of a script's text; null when it isn't there.
func _const(text: String, name: String) -> Variant:
	var at := text.find("\nconst %s := " % name)
	if at < 0:
		return null
	at += ("\nconst %s := " % name).length()
	var close := "]" if text[at] == "[" else "}"
	var out := PackedStringArray()
	for line in text.substr(at).split("\n"):
		out.append(line.get_slice(" #", 0).get_slice("\t#", 0))
		if (out.size() > 1 and line.begins_with(close)) or (out.size() == 1 and line.strip_edges().ends_with(close)):
			break
		if out.size() > 1 and line.strip_edges().ends_with(close) and _even("".join(out)):
			break
	var e := Expression.new()
	return e.execute() if e.parse(_no_trailing(" ".join(out))) == OK else null


func _even(text: String) -> bool:
	return text.count("[") == text.count("]") and text.count("{") == text.count("}")


func _no_trailing(text: String) -> String:
	return RegEx.create_from_string(",\\s*([\\]}])").sub(text, "$1", true)


func contents() -> Catalog:
	var c := _built()
	same("Zenith's own packs are read", c.problem, "")
	same("models of a zip: aliases, nearest the top, nothing hidden", [c.pack("zip:Zenith.zip")["models"].get("lab"), c.pack("zip:Zenith.zip")["models"].get("rock-1"), c.pack("zip:Zenith.zip")["models"].has("bad")],
		["my-lab.glb", "rock-1.gltf", false])
	same("its families", c.names_on("zip:Zenith.zip", "models"), ["assembling-machine-2", "lab", "rock", "transport-belt"])
	same("its items", c.names_on("zip:Zenith.zip", "items"), ["gear"])
	same("its icons", c.names_on("zip:Zenith.zip", "icons"), ["fluid/water", "gear", "virtual-signal/x"])
	same("its tiles", c.names_on("zip:Zenith.zip", "tiles"), ["grass-1", "only", "sand"])
	same("a tile's pictures in order", c.files_of("zip:Zenith.zip", "tiles", "sand"), ["tiles/sand/2.png", "tiles/sand/10.png"])
	same("its decoratives, one only hidden", c.names_on("zip:Zenith.zip", "decor"), ["moss", "weed"])
	same("models before pictures", c.files_of("zip:Zenith.zip", "decor", "moss"), ["decoratives/moss-2.glb", "decoratives/moss-1.png"])
	same("a folder with a folder in it", [c.names_on("dir:mine", "models"), c.names_on("dir:mine", "decor")], [["pumpjack"], ["weed"]])
	same("loose files", [c.names_on("loose", "models"), c.names_on("loose", "items")], [["loose-one"], ["loose-item"]])
	same("a built-in pack", [c.names_on("builtin:fue5", "models"), c.names_on("builtin:placeholders", "tiles")], [["lab", "pipe-cross", "pumpjack", "rocket-silo", "transport-belt"], ["grass-1"]])
	same("Factorio's", [c.names_on("builtin:factorio", "models"), c.names_on("builtin:factorio", "items"), c.names_on("builtin:factorio", "tiles"), c.names_on("builtin:factorio", "decor")],
		[["lab", "sign"], ["gear", "lab"], ["grass-1"], ["weed"]])
	same("names from the install, or tidied", [c.factorio.name_of("models", "wooden-chest"), c.factorio.name_of("items", "gear"), c.factorio.name_of("icons", "fluid/water"), c.factorio.name_of("models", "big-thing")],
		["Wooden chest", "Iron gear", "Water (fluid)", "Big thing"])
	check("a picture Godot imported", c.picture(c.pack("builtin:placeholders"), "tiles/grass-1.png") != null)
	check("Factorio's icon, tile and decorative", c.factorio.icon(c.icon_layers("lab"), 32) != null and c.factorio.tile(c.tiles["grass-1"]) != null and c.factorio.decorative(c.decor["weed"]) != null)
	_write(dir.path_join("factorio/outside.png"), _png(Color.RED))
	check("a picture of the install", c.factorio.file_picture("__base__/graphics/weed.png") != null)
	for out: String in ["../outside.png", "__base__/../../outside.png", "__.__./outside.png", "base/__.__./__.__./outside.png", "base/.__./.__./outside.png", "base/.. /.. /outside.png",
			"..\\outside.png", "base\\..\\..\\outside.png", dir.path_join("factorio/outside.png"), "/" + dir.path_join("factorio/outside.png"), ""]:
		same("no picture outside the install: \"%s\"" % out.replace(dir, "<dir>"), c.factorio.file_picture(out), null)
	DirAccess.remove_absolute(dir.path_join("factorio/outside.png"))
	var made := dir.path_join("made")
	_zip(made.path_join("ships.zip"), {"ships/addon.json": "{}", "ships/other/x.glb": glb, "ships/models/pack.json": JSON.stringify({"name": "Ships", "shading": "pbr"}),
		"ships/models/boat.glb": glb, "ships/models/items/boat.glb": glb})
	_write(made.path_join("rail/models/wagon.glb"), glb)
	var ours := [{"id": "addon:ships", "kind": "addon", "store": "zip", "under": "ships/models/", "path": made.path_join("ships.zip"), "problem": ""},
		{"id": "addon:rail", "kind": "addon", "store": "folder", "under": "", "path": made.path_join("rail/models"), "problem": ""}]
	var a := Catalog.new()
	a.build(ours, str(app.installs.now["dir"]), str(app.factorio.data))
	same("an add-on's models, in its zip or its folder", [a.names_on("addon:ships", "models"), a.names_on("addon:ships", "items"), a.names_on("addon:rail", "models")], [["boat"], ["boat"], ["wagon"]])
	same("its files are read, its pack.json too", [a.read(a.pack("addon:ships"), "boat.glb").size(), a.read(a.pack("addon:rail"), "wagon.glb").size(), a.pack("addon:ships")["info"].get("shading")], [glb.size(), glb.size(), "pbr"])
	app.factorio.data = ""
	same("without Factorio its pack is empty", _built().names_on("builtin:factorio", "models"), [])
	app.factorio.data = dir.path_join("factorio/data")
	return c


func _with(c: Catalog, saved: Dictionary) -> Choices:
	var cfg := ConfigFile.new()
	for k: String in saved:
		cfg.set_value("graphics" if k in ["pack_tiles", "look", "look_packs"] else "model_packs", k, saved[k])
	cfg.set_value("model_packs", "kept", "yes")
	cfg.save(dir.path_join("settings.cfg"))
	zenith = ZenithSettings.new(dir.path_join("settings.cfg"))
	app.zenith = zenith
	var ch := Choices.new(app, c)
	ch.reload(packs.list())
	return ch


const ORDER := ["zip:Zenith.zip", "dir:mine", "builtin:fue5", "builtin:wube3dp", "builtin:placeholders", "builtin:factorio", "loose"]

func in_use(c: Catalog) -> void:
	var ch := _with(c, {"order": ORDER, "choices": {}})
	same("by the order", [ch.in_use("models", "lab"), ch.in_use("models", "pumpjack"), ch.in_use("models", "transport-belt"), ch.in_use("models", "sign"), ch.in_use("models", "iron-ore")],
		["zip:Zenith.zip", "dir:mine", "zip:Zenith.zip", "builtin:factorio", "builtin:placeholders"])
	same("Zenith's own before Wube's and FUE5's, a player's pack before them", [ch.in_use("models", "wooden-chest"), ch.in_use("models", "rocket-silo"), ch.in_use("models", "assembling-machine-1"), ch.in_use("models", "assembling-machine-2")],
		["builtin:placeholders", "builtin:placeholders", "builtin:placeholders", "zip:Zenith.zip"])
	same("items, icons and what is hidden", [ch.in_use("items", "gear"), ch.in_use("icons", "gear"), ch.in_use("icons", "fluid/water"), ch.in_use("decor", "weed")], ["zip:Zenith.zip", "zip:Zenith.zip", "zip:Zenith.zip", "zip:Zenith.zip"])
	same("ground textures are off by themselves in this version", ch.in_use("tiles", "grass-1"), "builtin:factorio")
	same("and on", _with(c, {"order": ORDER, "pack_tiles": true}).in_use("tiles", "grass-1"), "zip:Zenith.zip")
	# Nobody chose: a look's own pack brings its ground, that pack's alone; a choice counts for every look.
	var look_list := func(saved: Dictionary, look: String) -> Choices:
		var by_look := _with(c, saved.merged({"order": ORDER, "look": look}))
		var list: Array = packs.list()
		for p: Dictionary in list:
			if p["id"] == "builtin:placeholders":
				p["look"] = "cozy-shaders/cozy"
		by_look.reload(list)
		return by_look
	same("ground textures by the look", [look_list.call({}, "cozy-shaders/cozy").in_use("tiles", "grass-1"), look_list.call({}, "factorio").in_use("tiles", "grass-1"),
		look_list.call({"look_packs": false}, "cozy-shaders/cozy").in_use("tiles", "grass-1"), look_list.call({"pack_tiles": false}, "cozy-shaders/cozy").in_use("tiles", "grass-1"),
		look_list.call({"pack_tiles": true}, "cozy-shaders/cozy").in_use("tiles", "grass-1")],
		["builtin:placeholders", "builtin:factorio", "builtin:placeholders", "builtin:factorio", "zip:Zenith.zip"])
	ch = _with(c, {"order": ORDER, "choices": {"lab": "builtin:wube3dp", "item:gear": "builtin:placeholders"}, "disabled": {"zip:Default.zip": ["transport-belt", "icon:gear"]}, "off": ["dir:mine"]})
	same("chosen, switched off, a pack off", [ch.in_use("models", "lab"), ch.in_use("items", "gear"), ch.in_use("models", "transport-belt"), ch.in_use("icons", "gear"), ch.in_use("models", "pumpjack")],
		["builtin:wube3dp", "builtin:placeholders", "builtin:fue5", "builtin:factorio", "builtin:fue5"])
	ch = _with(c, {"order": ["builtin:factorio"] + ORDER, "choices": {}})
	same("Factorio on top", [ch.in_use("models", "lab"), ch.in_use("models", "pumpjack"), ch.in_use("items", "gear"), ch.in_use("icons", "gear")], ["builtin:factorio", "dir:mine", "builtin:factorio", "builtin:factorio"])
	same("who has it", ch.having("models", "lab").map(func(p: Dictionary) -> String: return str(p["id"])), ["builtin:factorio", "zip:Zenith.zip", "builtin:fue5", "builtin:wube3dp", "builtin:placeholders"])
	check("the line of what is in use", ch.summary().begins_with("18 models in use from 7 packs."), ch.summary())


func _saved(key: String) -> Variant:
	var cfg := ConfigFile.new()
	cfg.load(dir.path_join("settings.cfg"))
	return cfg.get_value("model_packs", key) if cfg.has_section_key("model_packs", key) else null


func changes(c: Catalog) -> void:
	var ch := _with(c, {"order": ORDER})
	var new := {"active-provider-chest": "builtin:placeholders", "beacon": "builtin:placeholders", "big-biter": "builtin:placeholders", "big-spitter": "builtin:placeholders",
		"biter-spawner": "builtin:placeholders", "electric-furnace": "builtin:fue5", "lab": "builtin:placeholders", "storage-chest": "builtin:placeholders"}
	same("nothing saved: this version's choices", ch.choices, new)
	same("choosing", ch.choose("models", "pumpjack", "builtin:fue5"), "")
	var with := new.duplicate()
	with["pumpjack"] = "builtin:fue5"
	same("carries them on", [_saved("choices"), _saved("disabled"), _saved("order"), _saved("kept")], [with, null, ORDER, "yes"])
	app.installs.now["version"] = "0.3.3"
	same("0.3.3 had no order", packs.saved_order(), ORDER)
	ch = _with(c, {})
	same("0.3.3's own", [packs.saved_order(), ch.choices.size(), ch.tiles_on], [[], 5, true])
	ch.choose("items", "gear", "zip:Zenith.zip")
	same("and its choices carried on", _saved("choices"), {"big-biter": "builtin:placeholders", "big-spitter": "builtin:placeholders", "biter-spawner": "builtin:placeholders",
		"lab": "builtin:fue5", "pumpjack": "builtin:fue5", "item:gear": "zip:Zenith.zip"})
	app.installs.now["version"] = "0.3.4"
	ch = _with(c, {"order": ORDER, "choices": {"lab": "builtin:fue5"}, "disabled": {"zip:Zenith.zip": ["lab", "icon:water"]}})
	ch.choose("models", "lab", "zip:Zenith.zip")
	same("choosing switches it on there", [_saved("choices"), _saved("disabled")], [{"lab": "zip:Zenith.zip"}, {"zip:Zenith.zip": ["icon:water"]}])
	ch.choose("icons", "fluid/water", "zip:Zenith.zip")
	same("an icon goes by its name alone", [_saved("choices"), _saved("disabled")], [{"lab": "zip:Zenith.zip", "icon:water": "zip:Zenith.zip"}, {}])
	ch.choose("models", "lab", "")
	same("back to the order", _saved("choices"), {"icon:water": "zip:Zenith.zip"})
	ch.set_disabled("zip:Zenith.zip", "icons", ["fluid/water", "gear"], true)
	same("switched off, its choice gone", [_saved("choices"), _saved("disabled")], [{}, {"zip:Zenith.zip": ["icon:water", "icon:gear"]}])
	ch.set_disabled("zip:Zenith.zip", "icons", ["gear"], false)
	same("on again without a choice", [_saved("choices"), _saved("disabled")], [{}, {"zip:Zenith.zip": ["icon:water"]}])
	ch.set_disabled("zip:Zenith.zip", "tiles", ["grass-1", "sand"], false, true)
	same("several used", _saved("choices"), {"tile:grass-1": "zip:Zenith.zip", "tile:sand": "zip:Zenith.zip"})
	ch.reset_some("zip:Zenith.zip", "tiles", ["sand"])
	ch.reset_some("zip:Zenith.zip", "icons", ["fluid/water"])
	same("several back", [_saved("choices"), _saved("disabled")], [{"tile:grass-1": "zip:Zenith.zip"}, {}])
	ch.set_disabled("dir:mine", "decor", ["weed"], true)
	ch.reset_choices()
	same("reset", [_saved("choices"), _saved("disabled"), ch.nothing_set()], [{}, {}, true])
	# Shading: only what differs from the pack.json is kept.
	ch.set_pack_pbr("builtin:placeholders", true)
	ch.set_model_pbr("builtin:placeholders", "lab", false)
	same("shading of a pack and a model", [_saved("pbr_packs"), _saved("pbr_models"), ch.pack_pbr("builtin:placeholders"), ch.model_pbr("builtin:placeholders", "lab"), ch.model_pbr("builtin:placeholders", "pumpjack")],
		[{"builtin:placeholders": true}, {"builtin:placeholders|lab": false}, "mixed", false, true])
	ch.set_model_pbr("builtin:placeholders", "lab", true)
	ch.set_pack_pbr("builtin:placeholders", false)
	same("as it was: nothing kept", [_saved("pbr_packs"), _saved("pbr_models"), ch.pack_pbr("builtin:placeholders")], [{}, {}, "off"])
	same("a pack.json's own mix", [ch.pack_pbr("builtin:fue5"), ch.model_pbr("builtin:fue5", "pipe-cross"), ch.model_pbr("builtin:fue5", "lab")], ["mixed", false, true])
	ch.set_model_pbr("builtin:fue5", "lab", false)
	ch.set_model_pbr("zip:Zenith.zip", "gear", false, true)
	same("a model's and an item's", _saved("pbr_models"), {"builtin:fue5|lab": false, "zip:Zenith.zip|item:gear": false})
	ch.set_model_pbr("zip:Zenith.zip", "fast-transport-belt", false)
	check("a tier's is its base's", (_saved("pbr_models") as Dictionary).has("zip:Zenith.zip|transport-belt"), _saved("pbr_models"))
	ch.set_pack_pbr("builtin:fue5", true)
	same("the pack's switch clears its models'", [_saved("pbr_packs"), (_saved("pbr_models") as Dictionary).has("builtin:fue5|lab")], [{}, false])
	ch.reset_pack_pbr("zip:Zenith.zip")
	same("undone", _saved("pbr_models"), {})
	var before := FileAccess.get_file_as_bytes(dir.path_join("settings.cfg"))
	zenith.locked = true
	same("while Zenith runs nothing changes", [ch.choose("models", "lab", "builtin:fue5"), ch.set_disabled("dir:mine", "models", ["pumpjack"], true), ch.set_pack_pbr("builtin:fue5", false),
		ch.set_model_pbr("builtin:fue5", "lab", false), ch.reset_some("dir:mine", "models", ["lab"])], [Content.RUNNING, Content.RUNNING, Content.RUNNING, Content.RUNNING, Content.RUNNING])
	check("not a byte", FileAccess.get_file_as_bytes(dir.path_join("settings.cfg")) == before)
	zenith.locked = false


func models(c: Catalog) -> void:
	var good := Loader.load_model(c.read(c.pack("zip:Zenith.zip"), "my-lab.glb"), "my-lab.glb", true, Color.WHITE)
	check("a model loads", good.node != null and good.box.size.is_equal_approx(Vector3.ONE), [good.problem, good.box])
	same("not a model", Loader.load_model(c.read(c.pack("zip:Zenith.zip"), "rock-3.glb"), "rock-3.glb", true, Color.WHITE).problem, Loader.BAD)
	check("a file that isn't there", Loader.load_model(PackedByteArray(), "a.glb", true, Color.WHITE).problem != "")
	same("a cut one", Loader.load_model(glb.slice(0, glb.size() - 100), "a.glb", true, Color.WHITE).problem, Loader.BAD)
	var said := glb.slice(20, 20 + glb.decode_u32(12)).get_string_from_utf8()
	for change: Array in [["\"count\":36", "\"count\":4000000000"], ["\"count\":36", "\"count\":-1"], ["\"byteOffset\":", "\"byteOffset\":99999"], ["\"mesh\":0", "\"mesh\":7"],
			["\"POSITION\":", "\"POSITION\":9"], ["\"children\":[", "\"children\":[55,"]]:
		check("the made model has " + str(change[0]), said.contains(change[0]), said.left(900))
		var json: Dictionary = JSON.parse_string(said.replace(change[0], change[1]))
		same("a hostile one: " + str(change[1]), Loader.load_model(Loader._glb_of(json, Loader._chunk(glb)), "a.glb", true, Color.WHITE).problem, Loader.BAD)



## The made model with its JSON changed by `with`, as a file.
func _changed(with: Callable) -> PackedByteArray:
	var json := Loader._json_of(glb)
	with.call(json)
	return Loader._glb_of(json, Loader._chunk(glb))


## Files that name others, and files that ask for too much.
func hostile() -> void:
	var data := Loader._chunk(glb)
	var folder := version.path_join("models/named")
	var mark := dir.path_join("a-program-ran.txt")
	var program := "extends Texture2D\nstatic var ran := FileAccess.open(\"%s\", FileAccess.WRITE)\n" % mark
	var parts := Loader._json_of(glb)
	parts["buffers"] = [{"byteLength": data.size(), "uri": "data/my%20model.bin"}]
	parts["images"] = [{"uri": "red.png"}, {"uri": "data:image/png;base64," + Marshalls.raw_to_base64(_png(Color.GREEN))}]
	parts["textures"] = [{"source": 0}, {"source": 1}]
	parts["materials"] = [{"pbrMetallicRoughness": {"baseColorTexture": {"index": 0}}, "emissiveTexture": {"index": 1}}]
	var files := {"data/my model.bin": data, "red.png": _png(Color.RED), "parts.gltf": JSON.stringify(parts).to_utf8_buffer(), "other.gltf": JSON.stringify(parts).to_utf8_buffer(),
		"trap.png.import": "[remap]\nimporter=\"texture\"\ntype=\"Texture2D\"\npath=\"%s\"\n" % folder.path_join("trap.tres"), "trap.png": _png(Color.RED),
		"trap.tres": "[gd_resource type=\"Texture2D\" load_steps=2 format=3]\n[sub_resource type=\"GDScript\" id=\"1\"]\nscript/source = \"%s\"\n[resource]\nscript = SubResource(\"1\")\n" % program.c_escape()}
	for f in ["trap.tres", "trap.png", folder.path_join("trap.tres")]:
		files["trap-%d.glb" % files.size()] = _changed(func(j: Dictionary) -> void:
			j["images"] = [{"uri": f}]
			j["textures"] = [{"source": 0}]
			j["materials"] = [{"pbrMetallicRoughness": {"baseColorTexture": {"index": 0}}}])
	for f: String in files:
		_write(folder.path_join(f), files[f] if files[f] is PackedByteArray else str(files[f]).to_utf8_buffer())
	_zip(version.path_join("models/Named.zip"), files)
	var both := Catalog.new()
	both.build([{"id": "dir:named", "kind": "folder", "path": folder, "problem": ""}, {"id": "zip:Named.zip", "kind": "zip", "path": version.path_join("models/Named.zip"), "problem": ""}],
		str(app.installs.now["dir"]), "")
	for id: String in ["dir:named", "zip:Named.zip"]:
		var got := _shown(both, id, "parts.gltf")
		check("a .gltf with its data and pictures beside it, " + id, got.node != null and got.pictures.size() == 2 and got.pictures.map(func(p: Array) -> int: return (p[0] as PackedByteArray).size()) == [_png(Color.RED).size(), _png(Color.GREEN).size()],
			[got.problem, got.pictures.size()])
		for f: String in files:
			if f.begins_with("trap-"):
				got = _shown(both, id, f)
				check("%s in %s shows without what it names" % [f, id], got.node != null, got.problem)
	check("no program in a pack is ever run", not FileAccess.file_exists(mark))
	DirAccess.remove_absolute(version.path_join("models/Named.zip"))
	_remove(folder)
	var secret := dir.path_join("secret.bin")
	_write(secret, data)
	for uri: Variant in [secret, "../../secret.bin", "..\\..\\secret.bin", "%2e%2e/%2e%2e/secret.bin", "//localhost/share/x.bin", "file:///" + secret, 7, ""]:
		var asked: Array = []
		var b := _changed(func(j: Dictionary) -> void: j["buffers"][0]["uri"] = uri)
		var got := Loader.load_model(b, "a.glb", true, Color.WHITE, func(name: String) -> PackedByteArray:
			asked.append(name)
			return data)
		check("data named %s is never looked for" % [uri], got.problem == Loader.BAD and asked.is_empty(), [got.problem, asked])
	var many := func(j: Dictionary) -> void:
		j["accessors"].append({"componentType": 5126, "type": "VEC3", "count": 900000})
		j["meshes"][0]["primitives"] = range(400).map(func(_i: int) -> Dictionary: return {"attributes": {"POSITION": j["accessors"].size() - 1}})
	var deep := func(j: Dictionary) -> void:
		j["nodes"] = range(5000).map(func(i: int) -> Dictionary: return {"mesh": 0, "children": [i + 1]} if i < 4999 else {"mesh": 0})
		j["scenes"] = [{"nodes": [0]}]
	var clip := func(j: Dictionary) -> void:
		j["accessors"].append({"componentType": 5126, "type": "SCALAR", "count": 5})
		j["accessors"].append({"componentType": 5126, "type": "VEC3", "count": 2})
		j["animations"] = [{"samplers": [{"input": j["accessors"].size() - 2, "output": j["accessors"].size() - 1}], "channels": [{"sampler": 0, "target": {"node": 0, "path": "translation"}}]}]
	for bad: Array in [["one zero shape used by many", many], ["zeros for gigabytes", func(j: Dictionary) -> void: j["accessors"][0].merge({"count": 30000000}, true); j["accessors"][0].erase("bufferView")],
			["a tower of nodes", deep], ["a node under itself", func(j: Dictionary) -> void: j["nodes"] = [{"mesh": 0}, {"children": [2]}, {"children": [1]}]],
			["a scene of nodes that aren't there", func(j: Dictionary) -> void: j["scenes"] = [{"nodes": [77]}]], ["a scene that isn't there", func(j: Dictionary) -> void: j["scene"] = 3],
			["corners that aren't there", func(j: Dictionary) -> void: j["meshes"][0]["primitives"][0]["attributes"] = {"POSITION": _few(j)}],
			["a material that isn't there", func(j: Dictionary) -> void: j["meshes"][0]["primitives"][0]["material"] = 9],
			["a skin of nothing", func(j: Dictionary) -> void: j["nodes"][0]["skin"] = 0], ["a clip with less in it than it says", clip]]:
		var at := Time.get_ticks_msec()
		same("a hostile one: " + str(bad[0]), Loader.load_model(_changed(bad[1]), "a.glb", true, Color.WHITE).problem, Loader.BAD)
		check("and quickly", Time.get_ticks_msec() - at < 2000, Time.get_ticks_msec() - at)
	bones()
	clips()
	only_known()
	words()
	too_large()
	shapes()
	lists()
	many_nodes()
	var jpg := Image.create(40, 20, false, Image.FORMAT_RGB8).save_jpg_to_buffer()
	var webp := Image.create(40, 20, false, Image.FORMAT_RGB8).save_webp_to_buffer(true)
	var lossless := Image.create(40, 20, false, Image.FORMAT_RGBA8).save_webp_to_buffer()
	for p: PackedByteArray in [jpg, webp, lossless, _png(Color.RED, 40, 20)]:
		check("a picture's size is read first", Catalog._size_said(p) == Vector2i(40, 20) and Catalog.picture_from(p) != null, Catalog._size_said(p))
	for i in jpg.size() - 9:
		if jpg[i] == 0xFF and jpg[i + 1] == 0xC0:
			jpg[i + 5] = 0xFF
			break
	same("one that would be too large isn't opened", [Catalog._size_said(jpg).y > 60000, Catalog.picture_from(jpg)], [true, null])
	for kind: int in [0x01, 0xD0, 0xD8, 0xD9]:
		var odd := PackedByteArray([0xFF, 0xD8, 0xFF, kind, 0xFF, 0xFE])
		odd.resize(2 + 2 + 0xFFFE)
		odd.append_array([0xFF, 0xC0, 0, 17, 8, 0, 16, 0, 16, 3, 0, 0])
		same("a picture whose size can't be told, %x" % kind, [Catalog._size_said(odd), Catalog.picture_from(odd)], [Vector2i.ZERO, null])


## What Godot gets of a file: only what the loader knows.
func only_known() -> void:
	var odd := func(j: Dictionary) -> void:
		j["extensionsUsed"] = ["GODOT_single_root", "SOME_word"]
		j["skins"] = [{"joints": [j["nodes"].size()], "skeleton": 99, "more": 1}]
		j["nodes"].append({"name": "bone", "extras": {"a": 1}, "extensions": {"SOME_word": {}}, "camera": 3, "scale": "large"})
		j["nodes"][0]["skin"] = 0
		j["scenes"] = [{"nodes": range(j["nodes"].size()).filter(func(i: int) -> bool: return j["nodes"].all(func(n: Dictionary) -> bool: return not float(i) in n.get("children", []))), "extras": 1}]
		for key: String in ["meshes", "accessors", "bufferViews", "materials"]:
			j[key][0].merge({"extras": {"b": 2}, "extensions": {"SOME_word": {"c": 3}}, "strange": "d"})
		j["meshes"][0]["primitives"][0].merge({"extensions": {"SOME_word": {}}, "extras": 5})
		j["meshes"][0]["primitives"][0]["attributes"]["_ODD"] = j["meshes"][0]["primitives"][0]["attributes"]["POSITION"]
		j["materials"][0]["extensions"]["KHR_materials_emissive_strength"] = {"emissiveStrength": 2.0, "e": 4}
		j["images"] = [{"uri": "x.png", "name": "x"}, {"uri": "y.webp"}]
		j["textures"] = [{"source": 0, "extensions": {"EXT_texture_webp": {"source": 1}, "SOME_word": {}}, "name": "t"}]
		j["strange"] = {"f": 5}
	var file := _changed(odd)
	var json := Loader._json_of(file)
	var said := JSON.stringify(Loader._only(json))
	for word: String in ["SOME_word", "GODOT", "extras", "strange", "skeleton", "camera", "large", "_ODD", "x.png", "y.webp", "\"e\"", "extensionsUsed"]:
		check("%s isn't handed on" % word, not said.contains(word), said.left(1500))
	same("a WebP picture is", Loader._only(json)["textures"], [{"source": 1}])
	check("and how it glows", said.contains("\"emissiveStrength\":2"))
	check("a model with all that is shown", Loader.load_model(file, "a.glb", true, Color.WHITE).node != null)
	for needs: Array in [[["SOME_word"], Loader.NEEDS], [["EXT_texture_webp", "GODOT_single_root"], Loader.NEEDS], ["EXT_texture_webp", Loader.BAD], [[7], Loader.BAD], [Loader.WORDS.keys(), ""]]:
		same("one that needs %s" % [needs[0]], Loader.load_model(_changed(func(j: Dictionary) -> void: j["extensionsRequired"] = needs[0]), "a.glb", true, Color.WHITE).problem, needs[1])


## What materials say in words that aren't plain glTF.
func words() -> void:
	var look := func(material: Dictionary) -> ShaderMaterial:
		var got := Loader.load_model(_changed(func(j: Dictionary) -> void:
			j["images"] = [{"uri": Loader.DOT}]
			j["textures"] = [{"source": 0}]
			j["materials"] = [material]
			j["meshes"][0]["primitives"][0]["material"] = 0), "a.glb", true, Color.WHITE)
		return got.pictures[0][1][0][0] if got.pictures.size() == 1 else null
	var file := _changed(func(j: Dictionary) -> void: j["materials"] = [{"pbrMetallicRoughness": {"baseColorTexture": {"index": 0, "extensions": {"KHR_texture_transform": {"scale": [4, 2]}}}}}])
	same("where a picture lies isn't changed, as in Zenith", Loader._only(Loader._json_of(file))["materials"], [{"pbrMetallicRoughness": {"baseColorTexture": {"index": 0}}}])
	var old := {"KHR_materials_pbrSpecularGlossiness": {"diffuseFactor": [1, 0, 0, 1], "diffuseTexture": {"index": 0}}}
	file = _changed(func(j: Dictionary) -> void: j["materials"] = [{"extensions": old}, {"extensions": old, "pbrMetallicRoughness": {"baseColorFactor": [0, 1, 0, 1]}}])
	var json := Loader._json_of(file)
	Loader._take_old_colours(json)
	same("the older colours are used when there are no others", Loader._only(json)["materials"].map(func(m: Dictionary) -> Dictionary: return m["pbrMetallicRoughness"]),
		[{"metallicFactor": 0.0, "baseColorFactor": [1.0, 0.0, 0.0, 1.0], "baseColorTexture": {"index": 0}}, {"baseColorFactor": [0.0, 1.0, 0.0, 1.0]}])
	check("with their picture", look.call({"extensions": old}) != null)


## Pictures that would take too much together, and text that would.
func too_large() -> void:
	var data := Loader._chunk(glb)
	var with := func(count: int, side: int, same_one: bool) -> Loader.Loaded:
		var json := Loader._json_of(glb)
		var all := data.duplicate()
		json.merge({"images": [], "textures": [], "materials": []}, true)
		var primitive: Dictionary = json["meshes"][0]["primitives"][0]
		json["meshes"][0]["primitives"] = []
		var png := _png(Color.RED, side, side)
		for i in count:
			if i == 0 or not same_one:
				json["bufferViews"].append({"buffer": 0, "byteOffset": all.size(), "byteLength": png.size()})
				all.append_array(png)
			json["images"].append({"bufferView": json["bufferViews"].size() - 1})
			json["textures"].append({"source": i})
			json["materials"].append({"pbrMetallicRoughness": {"baseColorTexture": {"index": i}}})
			json["meshes"][0]["primitives"].append(primitive.merged({"material": i}, true))
		json["buffers"] = [{"byteLength": all.size()}]
		return Loader.load_model(Loader._glb_of(json, all), "a.glb", true, Color.WHITE)
	for p: Array in [[60, 1024, false, 60], [100, 1024, false, -1], [100, 1024, true, 1], [100, 64, false, 100], [60, 2048, false, 60]]:
		var got: Loader.Loaded = with.call(p[0], p[1], p[2])
		same("%d pictures %d wide, the same one: %s" % p.slice(0, 3), got.pictures.size() if got.node != null else -1, p[3])
	var img := Loader.decode(_png(Color.RED, 3000, 700))
	same("what one takes is known before", Loader.kept_size(_png(Color.RED, 3000, 700), 1024) / 10000, img.get_data_size() / 10000)
	var text := func(more: Variant, end: String) -> Loader.Loaded:
		var json := Loader._json_of(glb)
		json["buffers"] = [{"byteLength": data.size(), "uri": "data:application/octet-stream;base64," + Marshalls.raw_to_base64(data) + end}]
		json["more"] = more
		return Loader.load_model(JSON.stringify(json).to_utf8_buffer(), "a.gltf", true, Color.WHITE)
	var long := "A".repeat(6 * 1024 * 1024)
	same("a .gltf with much data in it", text.call([[], "data:x," + long], "").problem, "")
	for bad: Array in [["much text", long], ["many things", range(1500000).map(func(_i: int) -> Dictionary: return {})], ["many short data texts", range(600000).map(func(_i: int) -> String: return "data:")],
			["data without end", "data:" + "A".repeat(Loader.MAX_FULL_TEXT)]]:
		var at := Time.get_ticks_msec()
		same("one with " + str(bad[0]), Loader._json_of(JSON.stringify({"asset": {}, "more": bad[1]}).to_utf8_buffer()).size(), 0)
		check("is told soon", Time.get_ticks_msec() - at < 4000, Time.get_ticks_msec() - at)
	same("nor a .glb", Loader.load_model(_changed(func(j: Dictionary) -> void: j["more"] = long), "a.glb", true, Color.WHITE).problem, Loader.LARGE)
	same("which isn't called damaged", (with.call(100, 1024, false) as Loader.Loaded).problem, Loader.LARGE)


## The other shapes of a mesh, of which Godot makes a whole copy each.
func shapes() -> void:
	var zeros := func(j: Dictionary, type: String, count: int) -> int:
		j["accessors"].append({"componentType": 5126, "type": type, "count": count})
		return j["accessors"].size() - 1
	for type: String in ["VEC3", "VEC4"]:
		var file := _changed(func(j: Dictionary) -> void:
			var p: Dictionary = j["meshes"][0]["primitives"][0]
			var count: int = j["accessors"][int(p["attributes"]["POSITION"])]["count"]
			p["attributes"]["TANGENT"] = zeros.call(j, "VEC4", count)
			p["targets"] = [{"POSITION": zeros.call(j, "VEC3", count), "TANGENT": zeros.call(j, type, count)}])
		var got := Loader.load_model(file, "a.glb", true, Color.WHITE)
		same("a shape that changes tangents by " + type, got.problem, "" if type == "VEC3" else Loader.BAD)
	for many: Array in [[30000, 60, true], [30000, 100, false], [3, Loader.MAX_TARGETS + 1, false]]:
		var file := _changed(func(j: Dictionary) -> void:
			j["meshes"][0]["primitives"][0] = {"attributes": {"POSITION": zeros.call(j, "VEC3", many[0])}, "targets": range(many[1]).map(func(_i: int) -> Dictionary: return {})})
		var at := Time.get_ticks_msec()
		var got := Loader.load_model(file, "a.glb", true, Color.WHITE)
		check("%d corners in %d shapes: %s" % many, (got.node != null) == many[2] and Time.get_ticks_msec() - at < 5000, [got.problem, Time.get_ticks_msec() - at])


## Lists of numbers that lie in one block, or share what they change.
func lists() -> void:
	var data := Loader._chunk(glb)
	var json := Loader._json_of(glb)
	var plain := Loader.load_model(glb, "a.glb", true, Color.WHITE)
	for v: Dictionary in json["bufferViews"]:  # all in one block now
		v["byteLength"] = data.size() - int(v.get("byteOffset", 0))
	var place: Dictionary = json["accessors"][int(json["meshes"][0]["primitives"][0]["attributes"]["POSITION"])]
	var block := data.duplicate()
	var some := {"count": 2, "indices": {"componentType": 5123, "bufferView": json["bufferViews"].size(), "byteOffset": 4}, "values": {"bufferView": json["bufferViews"].size(), "byteOffset": 8}}
	json["bufferViews"].append({"buffer": 0, "byteOffset": block.size(), "byteLength": 1000})
	block.resize(block.size() + 1000)
	block.encode_u16(data.size() + 4, 1)
	block.encode_u16(data.size() + 6, 3)
	for i in 6:
		block.encode_float(data.size() + 8 + i * 4, 7.0 + i)
	json["buffers"] = [{"byteLength": block.size()}]
	var got := Loader.load_model(Loader._glb_of(json, block), "a.glb", true, Color.WHITE)
	check("lists in one block are read as in blocks of their own", got.node != null and got.arrays.values() == plain.arrays.values(), got.problem)
	place["sparse"] = some
	var changed := Loader.load_model(Loader._glb_of(json, block), "a.glb", true, Color.WHITE)
	var want: PackedVector3Array = plain.arrays.values()[0][0][Mesh.ARRAY_VERTEX].duplicate()
	want[1] = Vector3(7, 8, 9)
	want[3] = Vector3(10, 11, 12)
	check("and one that changes some of its numbers", changed.node != null and changed.arrays.values()[0][0][Mesh.ARRAY_VERTEX] == want, changed.problem)
	Loader._data_of(json, Loader._glb_of(json, block), Callable())
	var cut := Loader._cut(Loader._only(json))
	var sizes: Array = cut["bufferViews"].map(func(v: Dictionary) -> int: return v["byteLength"])
	check("Godot gets each without the rest of the block", sizes.size() == cut["accessors"].size() + 2 and sizes.max() < 1000, sizes)
	for l: Loader.Loaded in [plain, got, changed]:
		l.node.free()
	var many := func(sets: int, sparse: bool) -> bool:
		var count := 900000
		var j := {"asset": {}, "accessors": [{"componentType": 5126, "type": "VEC3", "count": count}, {"componentType": 5126, "type": "VEC2", "count": count}],
			"bufferViews": [{"byteOffset": 0, "byteLength": count * 8}], "meshes": [{"primitives": [{"attributes": {"POSITION": 0}}]}]}
		if sparse:
			j["accessors"][1]["sparse"] = {"count": count, "indices": {"componentType": 5125, "bufferView": 0}, "values": {"bufferView": 0}}
		for i in sets:
			j["meshes"][0]["primitives"][0]["attributes"]["TEXCOORD_%d" % i] = 1
		return Loader._is_sound(j, PackedByteArray())
	same("what sparse lists change counts too", [many.call(10, false), many.call(5, true), many.call(10, true)], [true, true, false])


func many_nodes() -> void:
	var sound := func(change: Callable) -> bool: return Loader.load_model(_changed(change), "a.glb", true, Color.WHITE).node != null
	var use := func(j: Dictionary, count: int) -> void:
		j["nodes"] = range(count).map(func(_i: int) -> Dictionary: return {"mesh": 0})
		j["scenes"] = [{"nodes": range(count)}]
	check("many nodes with one small mesh", sound.call(func(j: Dictionary) -> void: use.call(j, 500)))
	check("more than any model has", not sound.call(func(j: Dictionary) -> void: use.call(j, Loader.MAX_NODES + 1)))
	check("a node listed twice", not sound.call(func(j: Dictionary) -> void: j["scenes"][0]["nodes"].append(j["scenes"][0]["nodes"][0])))
	check("a large mesh used by many", not sound.call(func(j: Dictionary) -> void:
		j["accessors"].append({"componentType": 5126, "type": "VEC3", "count": 30000})
		j["meshes"][0]["primitives"] = [{"attributes": {"POSITION": j["accessors"].size() - 1}}]
		use.call(j, 100)))
	for meshes: int in [2, 60]:
		var bony := func(j: Dictionary) -> void:
			j["nodes"] = range(100).map(func(i: int) -> Dictionary: return {"name": "bone %d" % i})
			j["nodes"].append_array(range(meshes).map(func(_i: int) -> Dictionary: return {"mesh": 0, "skin": 0}))
			j["scenes"] = [{"nodes": range(100 + meshes)}]
			j["skins"] = [{"joints": range(100)}]
		check("%d meshes with 100 bones: %s" % [meshes, meshes == 2], sound.call(bony) == (meshes == 2))
	check("bones without their places", not sound.call(func(j: Dictionary) -> void:
		j["skins"] = [{"joints": [0], "inverseBindMatrices": 0}]))


## Sets of bones, which Godot trusts to come with their weights.
func bones() -> void:
	for sets: Array in [["JOINTS_0", "WEIGHTS_0"], ["JOINTS_0", "WEIGHTS_0", "JOINTS_1", "WEIGHTS_1"], ["JOINTS_0", "WEIGHTS_0", "JOINTS_1", "WEIGHTS_1", "JOINTS_2", "WEIGHTS_2"]]:
		check("a model with " + ", ".join(sets), Loader.load_model(_with_bones(sets), "a.glb", true, Color.WHITE).node != null)
	for sets: Array in [["JOINTS_0", "WEIGHTS_0", "JOINTS_1"], ["JOINTS_0", "WEIGHTS_0", "WEIGHTS_1"], ["JOINTS_0"], ["WEIGHTS_0"], ["JOINTS_1", "WEIGHTS_1"],
			["JOINTS_0", "WEIGHTS_0", "JOINTS_2", "WEIGHTS_2"], ["JOINTS_0", "WEIGHTS_0", "JOINTS_x", "WEIGHTS_x"]]:
		same("damaged: only " + ", ".join(sets), Loader.load_model(_with_bones(sets), "a.glb", true, Color.WHITE).problem, Loader.BAD)
	same("damaged: bones that aren't whole numbers", Loader.load_model(_with_bones(["JOINTS_0", "WEIGHTS_0"], 5126), "a.glb", true, Color.WHITE).problem, Loader.BAD)


func _with_bones(sets: Array, component := 5121) -> PackedByteArray:
	return _changed(func(j: Dictionary) -> void:
		var corners: Dictionary = j["meshes"][0]["primitives"][0]["attributes"]
		var count: Variant = j["accessors"][int(corners["POSITION"])]["count"]
		for name: String in sets:
			corners[name] = j["accessors"].size()
			j["accessors"].append({"componentType": component if name.begins_with("JOINTS") else 5126, "type": "VEC4", "count": count}))


func clips() -> void:
	for times: Array in [[0.0, 1.0, 35.0], [0.5, 0.5, 2.0]]:
		check("a clip with keys at %s" % [times], Loader.load_model(_with_clip(times), "a.glb", true, Color.WHITE).node != null)
	for times: Array in [[0.0, 1.0, 1e12], [0.0, 1.0, 100000.0], [0.0, 2.0, 1.0], [-1.0, 0.0, 1.0], [0.0, NAN, 1.0], [0.0, 1.0, INF]]:
		same("damaged: a clip with keys at %s" % [times], Loader.load_model(_with_clip(times), "a.glb", true, Color.WHITE).problem, Loader.BAD)
	same("damaged: more clips than can be made", Loader.load_model(_with_clip([0.0, 1.0, 299.0], 300), "a.glb", true, Color.WHITE).problem, Loader.BAD)


## The made model moved by so many clips with keys at these times.
func _with_clip(times: Array, clips_in_it := 1) -> PackedByteArray:
	var json := Loader._json_of(glb)
	var data := Loader._chunk(glb)
	var from := data.size()
	data.append_array(PackedFloat32Array(times).to_byte_array())
	json["buffers"] = [{"byteLength": data.size()}]
	json["bufferViews"].append({"buffer": 0, "byteOffset": from, "byteLength": times.size() * 4})
	json["accessors"].append({"bufferView": json["bufferViews"].size() - 1, "componentType": 5126, "type": "SCALAR", "count": times.size()})
	json["accessors"].append({"componentType": 5126, "type": "VEC3", "count": times.size()})
	var clip := {"samplers": [{"input": json["accessors"].size() - 2, "output": json["accessors"].size() - 1}], "channels": [{"sampler": 0, "target": {"node": 0, "path": "scale"}}]}
	json["animations"] = range(clips_in_it).map(func(_i: int) -> Dictionary: return clip)
	return Loader._glb_of(json, data)


## One corner for all the model's lists of them.
func _few(j: Dictionary) -> int:
	j["accessors"].append({"componentType": 5126, "type": "VEC3", "count": 1})
	return j["accessors"].size() - 1


func _shown(c: Catalog, id: String, file: String) -> Loader.Loaded:
	return (load("res://scripts/core/model_work.gd") as GDScript).call("load_whole", c, c.pack(id), file, "", true, Color.WHITE)


func _remove(folder: String) -> void:
	for sub in DirAccess.get_directories_at(folder):
		_remove(folder.path_join(sub))
	for f in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(f))
	DirAccess.remove_absolute(folder)


# --- the page ---------------------------------------------------------------------------------------------------------

func until(ready: Callable) -> bool:
	var end := Time.get_ticks_msec() + 8000
	while not ready.call():
		if Time.get_ticks_msec() > end:
			return false
		await process_frame
	return true


func viewer() -> void:
	_with(_built(), {"order": ORDER})
	app.size = Vector2(700, 500)
	var page := PacksPage.new()
	page.app = app
	app.add_child(page)
	page.set_anchors_preset(Control.PRESET_FULL_RECT)
	page.build()
	page.shown()
	await process_frame
	await process_frame
	check("nothing of the viewer is there before it is opened", page._viewer == null and not ResourceLoader.has_cached("res://scripts/ui/model_view.gd"))
	var all := page._list.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.text == "View models")
	same("every pack can be viewed", all.size(), packs.list().size())
	(all[0] as Button).pressed.emit()
	check("it opens", await until(func() -> bool: return page._viewer != null and page._viewer._rows.size() == 4))
	var v: Control = page._viewer
	same("on the pack that was clicked", [v.pack, v.tab, v._keys], ["zip:Zenith.zip", "models", ["assembling-machine-2", "lab", "rock", "transport-belt"]])
	same("its link", [v._link.visible, v._link.text, v._link.tooltip_text], [true, "Patreon", "https://www.patreon.com/cw/Vasillo"])
	check("no 3D before a model is picked", v._details.view._stage == null)
	v.pick("lab")
	check("a model is shown", await until(func() -> bool: return not v._details.view.busy) and v._details.view.problem == "" and v._details.view.has_moving(), v._details.view.problem)
	v._details.view.set_process(true)
	page.visible = false
	await process_frame
	await process_frame
	check("nothing moves while another page is open", not v._details.view.is_processing())
	page.visible = true
	same("every pack's version", v._details._cards.get_child_count(), 5)
	check("the row says who draws it", v._list.get_item_tooltip(1).contains("In use: Placeholders"), v._list.get_item_tooltip(1))
	var use: Array = v._details._cards.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.text == "Use this one")
	(use[0] as Button).pressed.emit()
	same("Use this one", (_saved("choices") as Dictionary)["lab"], "zip:Zenith.zip")
	await until(func() -> bool: return v._marks_from < 0)
	check("and the list says so", v._list.get_item_text(1).begins_with("\u2714 "), v._list.get_item_text(1))
	v.pick("rock")
	check("one of three can't be read", await until(func() -> bool: return not v._details.view.busy))
	v._details._variants.item_selected.emit(2)
	await until(func() -> bool: return not v._details.view.busy)
	same("and the view says it", v._details.view.problem, Loader.BAD)
	v._list.select(0, false)
	v._list.select(1, false)
	v._on_picked()
	same("several picked", v._details._name.text, "3 picked")
	v._find.text = "curve"
	v._fill()
	same("search finds a shape", v._keys, ["transport-belt"])
	v.pick("transport-belt")
	await until(func() -> bool: return not v._details.view.busy)
	same("and shows it", v._details.variant, "transport-belt-curve-left")
	v._find.text = ""
	v.show_pack("builtin:factorio")
	v.show_tab("tiles")
	v.pick("grass-1")
	await v._details.pictures_shown
	check("Factorio's own picture", (v._details._pictures.get_child(0).get_child(0) as TextureRect).texture != null)
	zenith.locked = true
	v.read_again()
	await until(func() -> bool: return v._locked.visible)
	check("nothing to press while Zenith runs", v._locked.visible and v._reset.disabled and v._details._cards.find_children("*", "Button", true, false).all(func(b: Button) -> bool: return b.disabled or b.text == "View"))
	zenith.locked = false
	v._on_reset()
	await process_frame
	await process_frame
	same("reset after a question", _saved("choices"), {})
	check("it fits the smallest window", v.get_combined_minimum_size().x <= 684, v.get_combined_minimum_size())
	v.show_pack("zip:Zenith.zip")
	v.show_tab("models")
	v.pick("lab")
	await until(func() -> bool: return v._details._cards.get_child_count() > 1)
	use =v._details._cards.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.text in ["Use this one", "Always use this"])
	same("only the button of the one in use isn't green", use.filter(func(b: Button) -> bool: return b.theme_type_variation != &"Button_go").map(func(b: Button) -> String: return b.text), ["Always use this"])
	check("and it says why that is in use", _words(v._details._cards).contains("In use, first in your order"), _words(v._details._cards))
	v.pick("rock")
	page.close_viewer()  # with a model on its way
	await create_timer(0.3).timeout
	check("closed: the list of packs is back", page._viewer == null and page._installed.visible)
	page.shown({"models": "zip:Zenith.zip", "on": "decor", "key": "moss"})
	check("opened on one thing", await until(func() -> bool: return page._viewer != null and page._viewer._details.key == "moss"))
	page.queue_free()
	await create_timer(0.3).timeout
	page = null
	(load("res://scripts/pages/model_viewer.gd") as GDScript).set("_kept", null)


# --- the packs' own pictures ------------------------------------------------------------------------------------------

func pictures() -> void:
	var found := load("res://scripts/core/pack_pictures.gd") as GDScript
	var own := func(files: Array, said: String) -> Array: return Array(Catalog.own_pictures(PackedStringArray(files), said))
	same("the picture a pack names, then pack.png, then icon.png", own.call(["icon.png", "pack.png", "logo.png"], "logo.png"), ["logo.png", "pack.png", "icon.png"])
	same("in the one folder of a zip", own.call(["Mine/pack.json", "Mine/art/logo.webp", "a/b/art/logo.webp"], "art\\logo.webp"), ["Mine/art/logo.webp"])
	same("one that isn't there", [own.call(["icon.png", "pack.png"], "no.png"), own.call(["Mine/icon.png"], "")], [["pack.png", "icon.png"], ["Mine/icon.png"]])
	same("Factorio's, which may not be there", own.call(["pack.png"], "factorio:data/core/graphics/logo.png"), ["factorio:core/graphics/logo.png", "pack.png"])
	for bad: String in ["../secret.png", ".hidden/x.png", "x.glb", "", "factorio:../x.png", "factorio:data/../../x.png", "factorio:base/data.lua"]:
		same("not \"%s\"" % bad, own.call(["../secret.png", ".hidden/x.png", "x.glb"], bad), [])

	var models := version.path_join("models")
	_zip(models.path_join("Named.zip"), {"pack.json": '{"icon_image": "art/logo.png"}', "art/logo.png": _png(Color.RED, 300, 150), "lab.glb": glb})
	_zip(models.path_join("Long.zip"), {"pack.json": '{"name": "%s"}' % "A long name ".repeat(12), "icon.png": _png(Color.RED), "lab.glb": glb})
	_zip(models.path_join("Tiles.zip"), {"pack.json": "{}", "tiles/grass-1.png": _png(Color.GREEN, 16, 16)})
	_zip(models.path_join("Wube.zip"), {"pack.json": '{"icon_image": "factorio:base/graphics/weed.png"}', "lab.glb": glb})
	_zip(models.path_join("Own.zip"), {"pack.json": '{"icon": "Lab"}', "lab.glb": glb, "aaa.glb": glb, "icons/item/lab.png": _png(Color.BLUE)})
	_zip(models.path_join("Liar.zip"), {"pack.json": '{"icon_image": "logo.png"}', "logo.png": "no picture", "aaa.glb": "no model"})
	_zip(models.path_join("Away.zip"), {"pack.json": '{"icon_image": "factorio:space-age/graphics/not-there.png"}', "pack.png": _png(Color.BLUE, 20, 20), "lab.glb": glb})
	_zip(models.path_join("Hurt.zip"), {"pack.json": '{"icon_image": "logo.png"}', "logo.png": "no picture", "icon.png": _png(Color.BLUE, 24, 24), "lab.glb": glb})
	_zip(models.path_join("Heavy.zip"), {"b/pack.json": '{"name": "Heavy"}', "aa/pack.json": '{"icon": "%s", "icon_image": "pack.png"}' % "x".repeat(3 << 20), "lab.glb": glb})
	_zip(models.path_join("Broken.zip"), {"readme.txt": "x"})
	_write(models.path_join("mine/Inner/pack.png"), _png(Color.YELLOW))
	_with(_built(), {"order": ORDER, "off": ["zip:Tiles.zip"]})
	var cache := Paths.cache_dir().path_join("pack-pictures")
	if DirAccess.dir_exists_absolute(cache):
		_remove(cache)
	var data := str(app.factorio.data)
	var got: Dictionary = found.call("look", packs.list(), version, data, {})
	var all: Dictionary = got["packs"]
	var said := {}
	for id: String in all:
		var img: Image = all[id]["picture"]
		said[id.get_slice(":", 1)] = [img.get_size(), img.get_pixel(0, 0).to_html(false)] if img != null else all[id]["model"]
	same("what each pack shows", [said["Named.zip"], said["mine"], said["Tiles.zip"], said["Wube.zip"]],
		[[Vector2i(128, 64), "ff0000"], [Vector2i(8, 8), "ffff00"], [Vector2i(16, 16), "00ff00"], [Vector2i(16, 16), "00ff00"]])
	same("one that can't be opened: the next", [said["Away.zip"], said["Hurt.zip"]], [[Vector2i(20, 20), "0000ff"], [Vector2i(24, 24), "0000ff"]])
	same("a pack.json that is too large isn't read", (got["catalog"].pack("zip:Heavy.zip")["info"] as Dictionary), {})
	same("or the model that stands for it", [said["Own.zip"], said["Zenith.zip"], said["placeholders"], said["Liar.zip"], said["loose"]],
		["lab", "assembling-machine-2", "assembling-machine-1", "aaa", "loose-one"])
	check("nothing of a pack Zenith refuses is read", not said.has("Broken.zip"))
	same("Factorio has none without its picture", all["builtin:factorio"]["picture"], null)
	var there := DirAccess.get_files_at(cache).size()
	same("kept for the next start, but nothing out of Factorio's folder", there, 5)
	var again: Dictionary = found.call("look", packs.list().filter(func(p: Dictionary) -> bool: return str(p["id"]) in ["zip:Named.zip", "dir:mine", "zip:Tiles.zip"]), version, data, {})
	check("then no pack is opened", again["catalog"] == null and (again["packs"]["zip:Named.zip"]["picture"] as Image).get_size() == Vector2i(128, 64), again)
	_zip(models.path_join("Named.zip"), {"pack.json": '{"icon_image": "art/logo.png"}', "art/logo.png": _png(Color.BLUE, 200, 200), "lab.glb": glb})
	again = found.call("look", packs.list(), version, data, {})
	same("a new version of a pack has its new picture", (again["packs"]["zip:Named.zip"]["picture"] as Image).get_pixel(0, 0), Color.BLUE)
	for i in 70:
		found.call("keep", "pack %d" % i, Image.create(2, 2, false, Image.FORMAT_RGBA8))
	same("the cache stays small", DirAccess.get_files_at(cache).size(), 60)

	var still := Image.create(300, 300, false, Image.FORMAT_RGBA8)
	still.fill(Color(0.15, 0.145, 0.14))
	same("a drawn one with nothing on it isn't taken", found.call("drawn", "empty", still), null)
	still.fill_rect(Rect2i(110, 110, 80, 80), Color.ORANGE)
	same("one with a model is, as small as it is shown", (found.call("drawn", "model", still) as Image).get_size(), Vector2i(128, 128))
	var dark := {}
	for shade: float in [0.05, 0.24, 0.45, 0.8]:
		still.fill_rect(Rect2i(110, 110, 80, 80), Color(shade, shade, shade))
		dark[shade] = found.call("is_dark", still)
	same("a model too dark for what is behind it is noticed, others aren't", dark, {0.05: true, 0.24: true, 0.45: false, 0.8: false})
	var ground: Color = Look.LIGHTER
	still.fill(ground)
	still.fill_rect(Rect2i(110, 110, 80, 80), Color(0.1, 0.1, 0.1))
	same("and stands out on the lighter ground", found.call("is_dark", still), false)

	var page: Control = await _packs_page()
	var places: Dictionary = page.get("_places")
	same("a place for each pack's picture", places.size(), packs.list().size())
	check("they come", await until(func() -> bool: return (places["zip:Named.zip"] as TextureRect).texture != null and not page.get("_pictures").busy))
	var here := func(id: String) -> bool: return (places[id] as TextureRect).texture != null and not (places[id].get_meta("none") as Control).visible
	check("a pack's own icon of its model when that can't be drawn", here.call("zip:Own.zip"))
	check("else Factorio's", here.call("builtin:placeholders"))
	check("and a small box for one without anything", not here.call("zip:Liar.zip") and (places["zip:Liar.zip"].get_meta("none") as Control).visible)
	page.call("refresh")
	await process_frame
	places = page.get("_places")
	check("at once when the list is made again", here.call("zip:Named.zip") and here.call("zip:Own.zip"))
	var kept: Dictionary = page.get("_pictures").get("_pictures")
	var none := kept.keys().filter(func(stamp: String) -> bool: return kept[stamp] == null).map(func(stamp: String) -> String: return stamp.get_slice("|", 0))
	check("that a pack has nothing is known too", none.has("builtin:factorio") and none.has("zip:Liar.zip"), none)
	_zip(models.path_join("Named.zip"), {"pack.json": "{}", "aaa.glb": "no model"})
	_zip(models.path_join("Away.zip"), {"readme.txt": "x"})
	page.call("refresh")
	await process_frame  # it begins after this one
	await until(func() -> bool: return not page.get("_pictures").busy)
	places = page.get("_places")
	check("a new version without a picture doesn't keep the old one, nor a pack that Zenith refuses now", not here.call("zip:Named.zip") and not here.call("zip:Away.zip"))
	_zip(models.path_join("Named.zip"), {"pack.json": '{"icon_image": "art/logo.png"}', "art/logo.png": _png(Color.BLUE, 200, 200), "lab.glb": glb})
	app.size = Vector2(700, 500)
	check("the page still fits the smallest window", page.get_combined_minimum_size().x <= 684, page.get_combined_minimum_size())
	page.get("_pictures").set("can_draw", true)
	page.get("_pictures").set("_pictures", {})
	page.call("refresh")
	await process_frame
	places = page.get("_places")
	var changed := [false]
	(page.get("_pictures") as Control).draw.connect(func() -> void: changed[0] = true)
	check("drawing one that can't be leaves the others, and asks for each frame it waits for", await until(func() -> bool:
		if changed[0]:  # Godot draws nothing else in a program that is still; and without a window it doesn't say so
			changed[0] = false
			RenderingServer.frame_post_draw.emit()
		return not page.get("_pictures").busy) and here.call("zip:Named.zip") and here.call("zip:Own.zip"))
	await process_frame
	same("and nothing of it stays", page.get("_pictures").get_child_count(), 0)
	page.queue_free()
	await create_timer(0.3).timeout
	for f: String in ["Named", "Long", "Tiles", "Wube", "Own", "Liar", "Away", "Hurt", "Heavy", "Broken"]:
		DirAccess.remove_absolute(models.path_join(f + ".zip"))
	DirAccess.remove_absolute(models.path_join("mine/Inner/pack.png"))


# --- in use and not ---------------------------------------------------------------------------------------------------

## The page's packs under each heading, top first.
func _groups(page: Control) -> Dictionary:
	var out := {}
	var now := ""
	for c: Node in page.get("_list").get_children():
		if c.has_meta("pack"):
			(out[now] as Array).append(str(c.get_meta("pack")))
			continue
		for l: Node in c.find_children("*", "Label", true, false):
			if (l as Label).text in ["Selected", "Available"]:
				now = (l as Label).text
				out[now] = []
	return out


func _control(page: Control, key: String) -> Control:
	for c: Node in page.get("_list").find_children("*", "Control", true, false):
		if str(c.get_meta("focus_key", "")) == key:
			return c as Control
	return null


func _words(under: Node) -> String:
	return "\n".join(PackedStringArray(under.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)))


func _cards_of(v: Control) -> Array:
	return v.get("_details").get("_cards").get_children().filter(func(c: Node) -> bool: return c is PanelContainer)


func _packs_page() -> Control:
	var page := PacksPage.new()
	page.app = app
	app.add_child(page)
	page.set_anchors_preset(Control.PRESET_FULL_RECT)
	page.build()
	page.shown()
	await process_frame
	await process_frame
	return page


func groups() -> void:
	var broken := version.path_join("models/Broken.zip")
	_zip(broken, {"readme.txt": "x"})
	_with(_built(), {"order": ORDER, "off": ["dir:mine", "builtin:wube3dp"], "choices": {"lab": "builtin:wube3dp"}})
	var page: Control = await _packs_page()
	var used := ["zip:Zenith.zip", "builtin:fue5", "builtin:placeholders", "builtin:factorio", "loose"]
	same("in use and not, each in its order", _groups(page), {"Selected": used, "Available": ["zip:Broken.zip", "dir:mine", "builtin:wube3dp"]})
	same("only those in use move", [_control(page, "loose/up") != null, _control(page, "dir:mine/up"), _control(page, "dir:mine/down")], [true, null, null])
	page.size = Vector2(1000, 700)
	for i in 4:
		await process_frame
	check("Up is beside View models", _control(page, "loose/up").global_position.y == _control(page, "loose/view").global_position.y, [page.size, page._narrow, _control(page, "loose/up").get_global_rect(), _control(page, "loose/view").get_global_rect()])
	app.size = Vector2(700, 500)
	page.size = app.size
	for i in 4:
		await process_frame
	check("and under it where there is less room", _control(page, "loose/up").global_position.y > _control(page, "loose/view").get_global_rect().end.y
		and _control(page, "loose/down").get_global_rect().end.x == _control(page, "loose/view").get_global_rect().end.x, _control(page, "loose/up").get_global_rect())
	check("the page fits the smallest window", page.get_combined_minimum_size().x <= 684, page.get_combined_minimum_size())
	check("a broken pack can't be switched on", (_control(page, "zip:Broken.zip/on") as CheckButton).disabled)
	var before: Array = [_saved("order"), _saved("off")]
	same("nor by the core", [packs.set_used("zip:Broken.zip", true), [_saved("order"), _saved("off")]], ["", before])

	(_control(page, "dir:mine/on") as CheckButton).button_pressed = true
	await process_frame
	used.push_front("dir:mine")
	same("switched on: on top", _groups(page)["Selected"], used)
	same("and saved so", [(_saved("order") as Array)[0], (_saved("off") as Array).has("dir:mine")], ["dir:mine", false])
	var order: Array = (_saved("order") as Array).duplicate()
	(_control(page, "builtin:fue5/on") as CheckButton).button_pressed = false
	await process_frame
	same("switched off: its place is kept", [_saved("order"), (_saved("off") as Array).has("builtin:fue5")], [order, true])

	var down := _control(page, "zip:Zenith.zip/down") as Button
	down.grab_focus()
	down.pressed.emit()
	await process_frame
	same("down: past the one that is off", _groups(page)["Selected"], ["dir:mine", "builtin:placeholders", "zip:Zenith.zip", "builtin:factorio", "loose"])
	var a := order.find("zip:Zenith.zip")
	var b := order.find("builtin:placeholders")
	order[a] = "builtin:placeholders"
	order[b] = "zip:Zenith.zip"
	same("which stays where it was", _saved("order"), order)
	var held := root.gui_get_focus_owner()
	same("the focus stays on the button", str(held.get_meta("focus_key", "")) if held != null else "", "zip:Zenith.zip/down")
	(_control(page, "zip:Zenith.zip/up") as Button).pressed.emit()
	await process_frame
	same("and up again", _groups(page)["Selected"], ["dir:mine", "zip:Zenith.zip", "builtin:placeholders", "builtin:factorio", "loose"])

	page.call("open_viewer", "zip:Zenith.zip")
	check("the viewer opens", await until(func() -> bool: return page.get("_viewer") != null and page.get("_viewer")._rows.has("lab")))
	var v: Control = page.get("_viewer")
	var pick: OptionButton = v._pick
	var menu: Array = range(pick.item_count).map(func(i: int) -> String: return ("-" + pick.get_item_text(i)) if pick.is_item_separator(i) else str(pick.get_item_metadata(i)))
	same("the dropdown is split the same way", menu, ["-Selected", "dir:mine", "zip:Zenith.zip", "builtin:placeholders", "builtin:factorio", "loose",
		"-Available", "zip:Broken.zip", "builtin:fue5", "builtin:wube3dp"])
	check("without a mark after a name", range(pick.item_count).all(func(i: int) -> bool: return not pick.get_item_text(i).contains("(off)")))
	same("on the pack shown", str(pick.get_item_metadata(pick.selected)), "zip:Zenith.zip")
	v.pick("lab")
	await until(func() -> bool: return not v._details.view.busy)
	same("no card for a pack that is off", _cards_of(v).size(), 3)
	check("none says it is off", not _words(v._details._cards).contains("This pack is off"), _words(v._details._cards))
	check("the choice of one is said", _words(v._details._cards).contains("You chose Wube3DP (Adapted), but that pack is off."), _words(v._details._cards))
	check("and it fits with that line", v.get_combined_minimum_size().x <= 684, v.get_combined_minimum_size())
	var back: Array = v._details._cards.find_children("*", "Button", true, false).filter(func(x: Button) -> bool: return x.text == "Use the packs' order")
	same("with the way back", back.size(), 1)
	if back.size() == 1:
		(back[0] as Button).pressed.emit()
	check("forgotten", not (_saved("choices") as Dictionary).has("lab") and not _words(v._details._cards).contains("You chose"), _words(v._details._cards))
	var at := menu.find("builtin:wube3dp")
	pick.select(at)
	pick.item_selected.emit(at)
	same("picked past the headings", v.pack, "builtin:wube3dp")
	v.pick("lab")
	await until(func() -> bool: return not v._details.view.busy)
	same("the one looked at keeps its card", _cards_of(v).size(), 4)
	check("and says it is off", _words(v._details._cards).contains("This pack is off"), _words(v._details._cards))
	page.queue_free()
	await create_timer(0.3).timeout
	(load("res://scripts/pages/model_viewer.gd") as GDScript).set("_kept", null)

	DirAccess.remove_absolute(broken)
	_with(_built(), {"order": ORDER, "off": []})
	page = await _packs_page()
	check("every pack in use is said", _groups(page)["Available"].is_empty() and _words(page.get("_list")).contains("Every pack is in use."), _words(page.get("_list")))
	page.queue_free()
	await process_frame
