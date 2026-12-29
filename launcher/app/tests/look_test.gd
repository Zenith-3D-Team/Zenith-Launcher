extends SceneTree
## How the model viewer draws (ui/model_look.gd, core/model_loader.gd, ui/model_view.gd), with models made here and, where the
## repository is around, against Zenith's own scripts and built-in packs. Nothing is drawn: pictures are looked at by hand.
##   -s res://tests/look_test.gd -- --scratch=<dir>   (launcher/tools/check.py gives it)

const Look := preload("res://scripts/ui/model_look.gd")
const Loader := preload("res://scripts/core/model_loader.gd")
const View := preload("res://scripts/ui/model_view.gd")

var passed := 0
var failed := 0
var client := ProjectSettings.globalize_path("res://").path_join("../../client").simplify_path()


func _initialize() -> void:
	numbers()
	game()
	kinds()
	files()
	pictures()
	belts()
	turret()
	built_in()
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

## A model of one triangle for each material, in a .glb. `corners`: more of a corner's numbers, as {"COLOR_0": "VEC4"}.
func _glb(materials: Array, corners := {}, more := {}) -> PackedByteArray:
	var kinds_of := {"POSITION": "VEC3", "NORMAL": "VEC3", "TEXCOORD_0": "VEC2"}
	kinds_of.merge(corners)
	var numbers_of := {"POSITION": [0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 0.0, 0.0], "NORMAL": [0.0, 1.0, 0.0, 0.0, 1.0, 0.0, 0.0, 1.0, 0.0]}
	var data := PackedByteArray()
	var json := {"asset": {"version": "2.0"}, "accessors": [], "bufferViews": [], "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0}], "materials": materials}
	var attributes := {}
	for name: String in kinds_of:
		var size := int(str(kinds_of[name]).right(1)) * 3
		var values := PackedFloat32Array(numbers_of.get(name, []))
		values.resize(size)
		attributes[name] = json["accessors"].size()
		json["bufferViews"].append({"buffer": 0, "byteOffset": data.size(), "byteLength": size * 4})
		json["accessors"].append({"bufferView": json["bufferViews"].size() - 1, "componentType": 5126, "count": 3, "type": kinds_of[name], "min": [0, 0, 0], "max": [1, 0, 1]})
		data.append_array(values.to_byte_array())
	json["buffers"] = [{"byteLength": data.size()}]
	json["meshes"] = [{"primitives": range(materials.size()).map(func(i: int) -> Dictionary: return {"attributes": attributes, "material": i})}]
	json.merge(more, true)
	return Loader._glb_of(json, data)


func _load(bytes: PackedByteArray, file := "thing.glb", pbr := true, tint := Color.WHITE, near := Callable()) -> Loader.Loaded:
	var got := Loader.load_model(bytes, file, pbr, tint, near)
	check("%s loads" % file, got.node != null, got.problem)
	return got


## Its surfaces' materials in their order.
func _materials(got: Loader.Loaded) -> Array:
	var out: Array = []
	for mi: MeshInstance3D in got.node.find_children("*", "MeshInstance3D", true, false) if got.node != null else []:
		for i in mi.mesh.get_surface_count():
			out.append(mi.get_active_material(i))
	if got.node is MeshInstance3D:
		var top := got.node as MeshInstance3D
		for i in top.mesh.get_surface_count():
			out.append(top.get_active_material(i))
	return out


func _said(m: ShaderMaterial, names: Array) -> Array:
	return names.map(func(n: String) -> Variant: return m.get_shader_parameter(n))


func _mode(m: ShaderMaterial) -> Array:
	return [m.shader.code.contains("#define CUT"), m.shader.code.contains("#define GLASS"), m.shader.code.contains("cull_disabled")]


func _png(c: Color) -> PackedByteArray:
	var img := Image.create(2, 2, false, Image.FORMAT_RGB8)
	img.fill(c)
	return img.save_png_to_buffer()


# --- the tests --------------------------------------------------------------------------------------------------------

func numbers() -> void:
	var l := Look.light
	check("the light's numbers are all there", l.has_all(["sun", "to_sun", "sky", "ground", "exposure", "tonemap", "fill", "sun_specular"]), l)
	same("a linear tonemap, the only one the shader has", int(l.get("tonemap", -1)), Environment.TONE_MAPPER_LINEAR)
	var n := Look._numbers
	check("the sun is above", (n["to_sun"] as Vector3).y > 0.5 and (n["to_sun"] as Vector3).is_normalized(), n)
	check("the soft light comes from the camera's side, above", (n["to_fill"] as Vector3).z > 0.7 and (n["to_fill"] as Vector3).y > 0.5, n["to_fill"])
	var sun: Array = l["sun"]
	var same_colour := (n["fill"] as Vector3).is_equal_approx(Vector3(sun[0], sun[1], sun[2]) / maxf(sun[0], maxf(sun[1], sun[2])) * float(l["fill"]))
	check("and has the sun's colour at its own strength", same_colour, n["fill"])
	var names := Look.MODEL.get_shader_uniform_list().map(func(u: Dictionary) -> String: return u["name"])
	if names.is_empty():  # a renderer that draws nothing doesn't know them: out of the text then
		for line: String in Look.MODEL.code.split("\n"):
			if line.begins_with("uniform "):
				names.append(line.get_slice(";", 0).get_slice(":", 0).get_slice("=", 0).strip_edges().get_slice(" ", 2))
	var all := Look.material(StandardMaterial3D.new(), "fast-transport-belt.glb", true, Color.WHITE, {})
	for key: String in ["sun", "to_sun", "sky", "ground", "exposure", "fill", "to_fill", "paint", "pbr", "parts", "shaded", "grime"]:
		check("the shader knows " + key, names.has(key) and all.get_shader_parameter(key) != null, all.get_shader_parameter(key))
	for key: String in ["belt", "belt_shape", "belt_way", "belt_speed", "chevron", "chevron_period", "glow", "lit", "dims", "fades", "turret", "picture", "picture_crisp",
			"rough_picture", "rough_picture_crisp", "normal_picture", "shade_picture", "glow_picture", "turret_mask", "crisp", "rough_pictured", "rough_crisp", "bumped"]:
		check("the shader has " + key, names.has(key), names)


## What is copied out of the game is still the game's.
func game() -> void:
	if not DirAccess.dir_exists_absolute(client.path_join("scripts")):
		return
	var library := FileAccess.get_file_as_string(client.path_join("scripts/world/model_library.gd"))
	var looks := FileAccess.get_file_as_string(client.path_join("scripts/world/looks.gd"))
	var preview := FileAccess.get_file_as_string(client.path_join("scripts/ui/factorio/model_preview.gd"))
	var turrets := FileAccess.get_file_as_string(client.path_join("scripts/world/turrets.gd"))
	var shader := FileAccess.get_file_as_string(client.path_join("shaders/factorio_material.gdshaderinc"))
	for c: Array in [[library, "BELT_SPEEDS", Look.BELT_SPEEDS], [library, "BELT_SPEED", Look.BELT_SPEED], [library, "BELT_CHEVRONS", Look.BELT_CHEVRONS],
			[library, "BELT_CHEVRON", Look.BELT_CHEVRON], [library, "BELT_CHEVRON_PERIODS", Look.BELT_CHEVRON_PERIODS], [library, "BELT_CHEVRON_PERIOD", Look.BELT_CHEVRON_PERIOD],
			[library, "TEXTURED_AO", Look.TEXTURED_SHADE], [looks, "FILL_PITCH", Look.FILL_PITCH], [looks, "FILL_YAW", Look.FILL_YAW],
			[looks, "FILL_SPECULAR", Look.FILL_SPECULAR], [preview, "BACKDROP", Look.BACKDROP], [preview, "FLOOR_SHADOW", Look.FLOOR_SHADOW]]:
		same("the game's " + str(c[1]), _const(c[0], c[1]), c[2])
	for t: String in Look.TURRETS:
		check("a turret of the game: " + t, turrets.contains("\"%s\": {" % t))
	for line: String in ["uniform vec2 part_light = vec2(0.95, 0.6);", "uniform float ground_grime_height = 0.45;", "const float BELT_PERIOD = 0.25;", "uniform float grime = 0.5;",
			"uniform vec4 part_weathering = vec4(0.4, 0.2, 0.6, 0.1);", "uniform vec3 grime_color : source_color = vec3(0.13, 0.11, 0.09);", "ALBEDO = col * mix(1.0, shade, 0.65);"]:
		check("the game's shader still says " + line, shader.contains(line))


## A constant's value out of a script's text; null when it isn't there.
func _const(text: String, name: String) -> Variant:
	var at := text.find("\nconst %s := " % name)
	if at < 0:
		return null
	at = text.find(":= ", at) + 3
	var e := Expression.new()
	var end := text.find("\n}", at) + 2 if text[at] == "{" and text.find("\n", at) < text.find("}", at) else text.find("\n", at)
	return e.execute() if e.parse(text.substr(at, end - at).get_slice("  #", 0)) == OK else null


func kinds() -> void:
	var got := _load(_glb([{"name": "a"}, {"name": "b", "doubleSided": true}, {"name": "c", "alphaMode": "MASK", "alphaCutoff": 0.3}, {"name": "d", "alphaMode": "MASK", "doubleSided": true},
		{"name": "e", "alphaMode": "BLEND", "pbrMetallicRoughness": {"baseColorFactor": [1, 1, 1, 0.5]}}, {"name": "f", "alphaMode": "BLEND", "doubleSided": true}]))
	var all := _materials(got)
	same("solid, cut out and see-through, from one side or both", all.map(_mode), [[false, false, false], [false, false, true], [true, false, false], [true, false, true],
		[false, true, false], [false, true, true]])
	check("where it is cut", absf(float(all[2].get_shader_parameter("cut_at")) - 0.3) < 0.001, all[2].get_shader_parameter("cut_at"))
	check("how clear it is", absf((all[4].get_shader_parameter("paint") as Vector4).w - 0.5) < 0.01, all[4].get_shader_parameter("paint"))
	check("six shaders at most, however many models", _materials(_load(_glb([{"name": "a"}])))[0].shader == all[0].shader)


func files() -> void:
	var metal := {"name": "steel", "pbrMetallicRoughness": {"baseColorFactor": [0.5, 0.25, 0.125, 1.0], "metallicFactor": 0.75, "roughnessFactor": 0.5}}
	var names := ["pbr", "parts", "shaded", "roughness", "metallic", "shade_strength"]
	var m: ShaderMaterial = _materials(_load(_glb([metal])))[0]
	same("a pbr file is drawn as it says", _said(m, names), [true, false, false, 0.5, 0.75, 1.0])
	check("its colour stays linear", (m.get_shader_parameter("paint") as Vector4).is_equal_approx(Vector4(0.5, 0.25, 0.125, 1.0)), m.get_shader_parameter("paint"))
	m = _materials(_load(_glb([metal]), "thing.glb", false))[0]
	same("another isn't", _said(m, names), [false, false, false, 0.5, 0.75, 1.0])
	check("and gathers grime", float(m.get_shader_parameter("grime")) > 0.0)
	var zenith := {"COLOR_0": "VEC4", "TEXCOORD_1": "VEC2", "TEXCOORD_2": "VEC2", "TEXCOORD_3": "VEC2", "TEXCOORD_4": "VEC2", "TEXCOORD_5": "VEC2"}
	for pbr: bool in [true, false]:
		m = _materials(_load(_glb([metal], zenith), "lab.glb", pbr))[0]
		same("Zenith's own coloured parts keep its shading, pbr %s" % pbr, _said(m, names), [false, true, true, 0.5, 0.75, 1.0])
	m = _materials(_load(_glb([metal], zenith), "big-biter.glb", false))[0]
	same("a creature's corners hold no colours", _said(m, names), [false, false, false, 0.5, 0.75, 1.0])
	m = _materials(_load(_glb([metal], {"COLOR_0": "VEC4"})))[0]
	same("nor does a corner's colour alone, as Blender writes it", m.get_shader_parameter("shaded"), false)
	var glowing := {"name": "lamp", "emissiveFactor": [1.0, 0.5, 0.0], "extensions": {"KHR_materials_emissive_strength": {"emissiveStrength": 4.0}}}
	m = _materials(_load(_glb([glowing], {}, {"extensionsUsed": ["KHR_materials_emissive_strength"]})))[0]
	same("a lamp is off", _said(m, ["lit", "dims", "fades"]), [0.0, true, true])
	check("but keeps its light", (m.get_shader_parameter("glow") as Vector3).is_equal_approx(Vector3(4.0, 2.0, 0.0)), m.get_shader_parameter("glow"))
	m = _materials(_load(_glb([glowing]), "sub/items/lamp.glb"))[0]
	same("an item glows", _said(m, ["lit", "dims", "fades", "pbr"]), [1.0, false, false, true])
	var paint := {"name": "tier_paint", "pbrMetallicRoughness": {"baseColorFactor": [0.76, 0.39, 0.02, 1.0]}}
	var red := Color("e14c44")
	m = _materials(_load(_glb([paint], zenith), "splitter.glb", false, red))[0]
	check("a tier's paint", (m.get_shader_parameter("paint") as Vector4).is_equal_approx(Vector4(Look.linear(red).x, Look.linear(red).y, Look.linear(red).z, 1.0)) and not m.get_shader_parameter("parts"),
		m.get_shader_parameter("paint"))
	m = _materials(_load(_glb([paint], zenith), "transport-belt.glb", false, Color("d41001")))[0]
	check("a belt's frame is steel in every tier", m.get_shader_parameter("parts"))
	var bare := _glb([metal])
	var json := Loader._json_of(bare)
	json["meshes"][0]["primitives"][0].erase("material")
	json.erase("materials")
	same("a surface without a material is drawn too", _materials(_load(Loader._glb_of(json, Loader._chunk(bare))))[0] is ShaderMaterial, true)


func pictures() -> void:
	var files_of := {"colour.png": _png(Color.RED), "rough.png": _png(Color.GREEN), "normal.png": _png(Color(0.5, 0.5, 1.0)), "glow.png": _png(Color.WHITE)}
	var more := {"images": files_of.keys().map(func(n: String) -> Dictionary: return {"uri": n}), "samplers": [{"magFilter": 9728}, {"magFilter": 9729}],
		"textures": [{"source": 0, "sampler": 0}, {"source": 1, "sampler": 1}, {"source": 2}, {"source": 3}, {"source": 1, "sampler": 0}]}
	var near := func(n: String) -> PackedByteArray: return files_of.get(n, PackedByteArray())
	var m := {"name": "a", "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicRoughnessTexture": {"index": 1}}, "occlusionTexture": {"index": 1}, "normalTexture": {"index": 2, "scale": 0.5},
		"emissiveTexture": {"index": 3}, "emissiveFactor": [1, 1, 1]}
	var got := _load(_glb([m, {"name": "b", "normalTexture": {"index": 0}, "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicRoughnessTexture": {"index": 4}}}], {}, more), "a.glb", true, Color.WHITE, near)
	var all := _materials(got)
	var where := {}
	for p: Array in got.pictures:
		for use: Array in p[1]:
			where["%s %s" % [(use[0] as Resource).resource_name, use[1]]] = files_of.find_key(p[0])
	same("each picture goes where it belongs, square pixels apart, and a colour is no bump", where, {"a picture_crisp": "colour.png", "a rough_picture": "rough.png", "a shade_picture": "rough.png",
		"a normal_picture": "normal.png", "a glow_picture": "glow.png", "b picture_crisp": "colour.png", "b rough_picture_crisp": "rough.png"})
	same("each once", got.pictures.size(), 4)
	for p: Array in got.pictures:
		var texture := ImageTexture.create_from_image(Loader.decode(p[0]))
		for use: Array in p[1]:
			View._dress(use[0], use[1], texture)
	same("and is switched on there", _said(all[0], ["pictured", "crisp", "rough_pictured", "rough_crisp", "bumped", "normal_scale", "dims", "shade_strength"]), [true, true, true, false, true, 0.5, false, 2.0])
	same("on the other too", _said(all[1], ["pictured", "crisp", "rough_pictured", "rough_crisp", "bumped"]), [true, true, true, true, null])
	check("in the shader's own places", all[0].get_shader_parameter("picture_crisp") is Texture2D and all[0].get_shader_parameter("rough_picture") is Texture2D and all[0].get_shader_parameter("picture") == null)
	var hostile := _load(_glb([{"name": "a", "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}}}], {}, {"images": [{"uri": "../x.png"}], "textures": [{"source": 0}]}), "a.glb", true, Color.WHITE, near)
	same("a name that leads elsewhere brings nothing", hostile.pictures, [])


func belts() -> void:
	var surface := {"name": "Belt_Surface"}
	var names := ["belt", "belt_shape", "belt_way", "belt_speed", "chevron", "chevron_period"]
	for b: Array in [["transport-belt.glb", Color.WHITE, 0, 1.0, 1.875, "edac04", 0.5], ["fast-transport-belt-curve-left.glb", Color.WHITE, 1, 1.0, 3.75, "e21400", 1.0],
			["express-transport-belt-curve-right.glb", Color.WHITE, 2, 1.0, 5.625, "00a4dd", 1.0], ["turbo-underground-belt-output.glb", Color.WHITE, 0, -1.0, 7.5, "91c42e", 2.0],
			["transport-belt.glb", Color("009ccf"), 0, 1.0, 5.625, "00a4dd", 1.0], ["underground-belt-input.glb", Color("9ea3a6"), 0, 1.0, 1.875, "edac04", 0.5]]:
		var m: ShaderMaterial = _materials(_load(_glb([surface, {"name": "frame"}]), b[0], false, b[1]))[0]
		same("%s, %s" % [b[0], b[1]], _said(m, names), [true, b[2], b[3], b[4], Look.linear(Color(str(b[5]))), b[6]])
	same("only its surface", _materials(_load(_glb([surface, {"name": "frame"}]), "transport-belt.glb"))[1].get_shader_parameter("belt"), null)
	var seen_through := {"name": "Belt_Surface", "alphaMode": "BLEND", "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}}}
	same("a belt with holes in its picture is cut out", _mode(_materials(_load(_glb([seen_through], {}, {"images": [{}], "textures": [{"source": 0}]}), "transport-belt.glb"))[0]), [true, false, false])


func turret() -> void:
	var mask := _png(Color.WHITE)
	var near := func(n: String) -> PackedByteArray: return mask if n == Look.TURRET_MASK else PackedByteArray()
	var got := _load(_glb([{"name": "Gun_Turret"}, {"name": "Belt"}]), "gun-turret.glb", true, Color.WHITE, near)
	var all := _materials(got)
	same("where a turret is orange", got.pictures, [[mask, [[all[0], "turret_mask"]]]])
	View._dress(all[0], "turret_mask", ImageTexture.create_from_image(Loader.decode(mask)))
	same("as the picture says", all.map(func(m: ShaderMaterial) -> float: return m.get_shader_parameter("turret")), [2.0, 1.0])
	same("nothing else is", _load(_glb([{"name": "Gun_Turret"}]), "lab.glb", true, Color.WHITE, near).pictures, [])


## Real files, where they are.
func built_in() -> void:
	var packs := client.path_join("assets/models/packs")
	if not DirAccess.dir_exists_absolute(packs):
		return
	for f: Array in [["wube3dp/transport-belt", false, {"belt_surface": [true, false, true, true], "tier_paint": [null, false, true, true]}],
			["wube3dp/iron-chest", true, {"pbr_body": [null, true, false, false]}], ["fue5/iron-chest", true, {"fue5_iron-chest": [null, true, false, true]}]]:
		var said := {}
		for m: ShaderMaterial in _materials(_load(FileAccess.get_file_as_bytes(packs.path_join(f[0] + ".glb")), str(f[0]) + ".glb", f[1])):
			said[m.resource_name] = _said(m, ["belt", "pbr", "parts", "shaded"])
		same(f[0], said, f[2])
