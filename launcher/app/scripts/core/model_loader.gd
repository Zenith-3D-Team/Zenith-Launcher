extends RefCounted
## A model file's bytes made into a scene, on a worker: only what comes out of it is handed to the main thread, and its
## pictures one by one, as sending them to the graphics card there takes a while each.
##
## Its materials become ui/model_look.gd's, which draw as Zenith does: also with what Zenith's own models carry per corner
## (docs/MODEL-PACK-STANDARD.md: a part's colour in TEXCOORD_4 and _5, a tint and how open the corner is in COLOR).

const Catalog := preload("res://scripts/core/model_catalog.gd")
const Look := preload("res://scripts/ui/model_look.gd")
const Whole := preload("res://scripts/core/model_whole.gd")

const MAX_CORNERS := 2000000  # of all its meshes, one used twice counted twice
const MAX_NUMBERS := 40000000  # read out of its data for them and its clips: Godot takes eight bytes for each at first
const MAX_ZEROS := 1000000  # corners without data in the file, which cost whoever made it nothing
const MAX_DATA := 512 * 1024 * 1024
const MAX_TEXT := 4 * 1024 * 1024  # of its JSON, which takes some eighty times that while it is read
const MAX_FULL_TEXT := 32 * 1024 * 1024  # with the data written in it
const LONG_DATA := 1024  # from here on such data doesn't count as text
const MAX_PICTURES := 384 * 1024 * 1024  # bytes of all its pictures, as they are in the file and as they are kept
const MAX_NODES := 2500  # and of each other kind of thing in the file
const MAX_TARGETS := 256  # other shapes of one mesh
const MAX_JOINTS := 5000  # of all its skins, and again for each node that has one
const A_SURFACE := 100  # corners: what one costs beside its own
const MAX_DEPTH := 200
const LONGEST_CLIP := 300.0  # seconds
const CLIP_STEPS := 1000000000.0  # Godot makes a key of each frame of a clip, and looks through the clip's own for it
const STEPS_A_KEY := 500.0  # what making one costs beside that
const BOX_CORNERS := 20000  # looked at of each surface that bones move
const MAX_SIDE := 1024  # pixels: the view is about half that
const NEAREST := 9728  # a glTF sampler's word for square pixels
const SMALL_SIDE := 512  # for what only changes the light on it
## Zenith's creatures keep masks where the other models have colours (client/data/creature_skins.json).
const CREATURES := ["biter", "spitter", "worm", "spawner", "pentapod", "stomper-shell", "demolisher"]
const BYTES := {5120: 1, 5121: 1, 5122: 2, 5123: 2, 5125: 4, 5126: 4}
const PARTS := {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT2": 4, "MAT3": 9, "MAT4": 16}
const TYPES := {"POSITION": ["VEC3"], "NORMAL": ["VEC3"], "TANGENT": ["VEC4"], "TEXCOORD": ["VEC2"], "COLOR": ["VEC3", "VEC4"], "JOINTS": ["VEC4"],
	"WEIGHTS": ["VEC4"]}
const MOVES := {"translation": "VEC3", "scale": "VEC3", "rotation": "VEC4"}
## What a file may need beside plain glTF. As in Zenith, a texture's own offset and scale aren't used (its standard for packs,
## R6.7), a material that is to have no light is lit, and lights are left out.
const WORDS := {"KHR_materials_emissive_strength": true, "EXT_texture_webp": true, "KHR_texture_transform": true, "KHR_materials_unlit": true,
	"KHR_lights_punctual": true, "KHR_materials_pbrSpecularGlossiness": true}
enum { WHOLE, NUMBER, NUMBERS, YES, TEXT }  # WHOLE counts or names something, NUMBERS is a list of any
## All of a file that Godot gets to read, and what each thing is. Its pictures and textures are said by _textures(), and
## which extensions it uses not at all.
const SLOT := {"index": WHOLE, "texCoord": WHOLE, "scale": NUMBER}
const VIEW := {"bufferView": WHOLE, "byteOffset": WHOLE, "componentType": WHOLE}
const READ := {
	"scene": WHOLE,
	"scenes": [{"name": TEXT, "nodes": [WHOLE]}],
	"nodes": [{"name": TEXT, "mesh": WHOLE, "skin": WHOLE, "children": [WHOLE], "matrix": NUMBERS, "translation": NUMBERS, "rotation": NUMBERS,
		"scale": NUMBERS}],
	"meshes": [{"name": TEXT, "weights": NUMBERS, "primitives": [{"material": WHOLE, "mode": WHOLE, "indices": WHOLE,
		"attributes": {"POSITION": WHOLE, "NORMAL": WHOLE, "TANGENT": WHOLE, "COLOR_0": WHOLE, "JOINTS_0": WHOLE, "WEIGHTS_0": WHOLE, "JOINTS_1": WHOLE,
			"WEIGHTS_1": WHOLE, "TEXCOORD_0": WHOLE, "TEXCOORD_1": WHOLE, "TEXCOORD_2": WHOLE, "TEXCOORD_3": WHOLE, "TEXCOORD_4": WHOLE,
			"TEXCOORD_5": WHOLE, "TEXCOORD_6": WHOLE, "TEXCOORD_7": WHOLE, "TEXCOORD_8": WHOLE, "TEXCOORD_9": WHOLE},
		"targets": [{"POSITION": WHOLE, "NORMAL": WHOLE, "TANGENT": WHOLE}]}]}],
	"materials": [{"name": TEXT, "doubleSided": YES, "alphaMode": TEXT, "alphaCutoff": NUMBER, "emissiveFactor": NUMBERS, "emissiveTexture": SLOT,
		"normalTexture": SLOT, "occlusionTexture": SLOT, "extensions": {"KHR_materials_emissive_strength": {"emissiveStrength": NUMBER}},
		"pbrMetallicRoughness": {"baseColorFactor": NUMBERS, "metallicFactor": NUMBER, "roughnessFactor": NUMBER, "baseColorTexture": SLOT,
			"metallicRoughnessTexture": SLOT}}],
	"skins": [{"name": TEXT, "joints": [WHOLE], "inverseBindMatrices": WHOLE}],
	"animations": [{"name": TEXT, "samplers": [{"input": WHOLE, "output": WHOLE, "interpolation": TEXT}],
		"channels": [{"sampler": WHOLE, "target": {"node": WHOLE, "path": TEXT}}]}],
	"accessors": [{"bufferView": WHOLE, "byteOffset": WHOLE, "componentType": WHOLE, "count": WHOLE, "type": TEXT, "normalized": YES,
		"sparse": {"count": WHOLE, "indices": VIEW, "values": VIEW}}],
	"bufferViews": [{"buffer": WHOLE, "byteOffset": WHOLE, "byteLength": WHOLE, "byteStride": WHOLE}],
	"buffers": [{"byteLength": WHOLE}],
}
## A picture of one dot.
const DOT := "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=="
const BAD := "The model file is damaged."
const NEEDS := "This model needs something the launcher can't show."
const LARGE := "This model is too large for the launcher to show."


## A loaded model. Its node belongs to nobody until the view takes it, so it goes with this when nobody does.
class Loaded extends RefCounted:
	var node: Node = null
	var box := AABB()
	var pictures: Array = []  # [the file's bytes, [[material, the name of the picture in it], ...]] each
	var arrays := {}  # its meshes' own, to measure it by; empty once it is whole (model_work.gd)
	var problem := ""
	var bytes := 0  # about what its shapes take on the graphics card

	func take() -> Node:
		var out := node
		node = null
		return out

	func _notification(what: int) -> void:
		if what == NOTIFICATION_PREDELETE and node != null:
			node.free()


## `near`: (name) -> bytes, a file of the same pack beside this one; without it a model that needs others can't be shown.
static func load_model(bytes: PackedByteArray, file: String, pbr: bool, tint: Color, near := Callable()) -> Loaded:
	var out := Loaded.new()
	if bytes.is_empty():
		out.problem = "The model file can't be read."
		return out
	if not _is_short(_text_of(bytes)):
		out.problem = LARGE
		return out
	var data := PackedByteArray()
	var json := _json_of(bytes)
	if not _knows(json.get("extensionsRequired", [])):
		out.problem = NEEDS
		return out
	if not json.is_empty():
		var got := _data_of(json, bytes, near)
		data = got[1]
		if not bool(got[0]) or not _is_sound(json, data):
			json = {}
	if json.is_empty():
		out.problem = BAD
		return out
	_take_old_colours(json)
	var state := GLTFState.new()
	state.handle_binary_image_mode = GLTFState.HANDLE_BINARY_IMAGE_MODE_DISCARD_TEXTURES
	var doc := GLTFDocument.new()
	if doc.append_from_buffer(_glb_of(_cut(_only(json)), data), "", state) != OK:
		out.problem = BAD
		return out
	var item := "items" in file.get_base_dir().to_lower().split("/")
	var made := _shade(json, state, file, pbr, tint, item)
	if not _collect_pictures(json, data, made, near, out.pictures):
		out.pictures = []
		out.problem = LARGE
		return out
	var node := doc.generate_scene(state)
	if node == null:
		out.problem = BAD
		return out
	Whole.rest(node)
	for gm: GLTFMesh in state.meshes:
		if gm != null and gm.mesh != null:
			out.arrays[gm.mesh.get_mesh()] = range(gm.mesh.get_surface_count()).map(func(i: int) -> Array: return gm.mesh.get_surface_arrays(i))
	out.node = node
	if not measure(out):
		node.free()
		out.node = null
		out.problem = "There is nothing to see in this model file."
		return out
	out.bytes = _shapes_size(node, {})
	return out


# --- the file, before Godot's reader gets it ----------------------------------------------------------------------------
#
# A pack comes from anybody, so its models are checked and made whole here first. The launcher reads the data and pictures
# that belong to the pack itself, and hands Godot one .glb with the data in it and a dot for each picture: no names.

static func _is_glb(bytes: PackedByteArray) -> bool:
	return bytes.size() >= 4 and bytes.decode_u32(0) == 0x46546C67


## Its JSON, empty when that isn't where it says.
static func _text_of(bytes: PackedByteArray) -> PackedByteArray:
	if not _is_glb(bytes):
		return bytes
	if bytes.size() < 20 or bytes.decode_u32(4) != 2 or bytes.decode_u32(8) > bytes.size() or bytes.decode_u32(16) != 0x4E4F534A:
		return PackedByteArray()
	var size := bytes.decode_u32(12)
	return bytes.slice(20, 20 + size) if size <= bytes.size() - 20 else PackedByteArray()


static func _json_of(bytes: PackedByteArray) -> Dictionary:
	var text := _text_of(bytes)
	if text.is_empty() or not _is_short(text):
		return {}
	var j := JSON.new()
	return j.data if j.parse(text.get_string_from_utf8()) == OK and j.data is Dictionary else {}


## Whether its JSON isn't too long to be read, the data written in it left out.
static func _is_short(text: PackedByteArray) -> bool:
	if text.size() > MAX_FULL_TEXT:
		return false
	var left := text.size()
	var at := 0
	while left > MAX_TEXT:
		var from := text.find(34, at)  # a quote; there is none in such data, so the next one ends it
		var to := text.find(34, from + 1) if from >= 0 else -1
		if to < 0:
			return false
		if to - from > LONG_DATA and text.slice(from + 1, from + 6).get_string_from_ascii() == "data:":
			left -= to - from
			at = to + 1
		else:
			at = to
			if at - (text.size() - left) > MAX_TEXT:
				return false
	return true


## The data in a .glb itself.
static func _chunk(bytes: PackedByteArray) -> PackedByteArray:
	if not _is_glb(bytes):
		return PackedByteArray()
	var at := 20 + bytes.decode_u32(12)
	if at + 8 > bytes.size() or bytes.decode_u32(at + 4) != 0x004E4942:
		return PackedByteArray()
	return bytes.slice(at + 8, at + 8 + mini(bytes.decode_u32(at), bytes.size() - at - 8))


## [whether it is all there, the data of all its buffers in one piece]. The views in `json` are of that piece then.
static func _data_of(json: Dictionary, bytes: PackedByteArray, near: Callable) -> Array:
	var data := PackedByteArray()
	var parts: Array = []  # [where it starts, how long it is]
	var buffers := _list(json, "buffers")
	for i in buffers.size():
		var b: Dictionary = buffers[i] if buffers[i] is Dictionary else {}
		var long := _whole(b.get("byteLength"), -1)
		if long < 0 or data.size() + long > MAX_DATA:
			return [false, data]
		var part := _named(b["uri"], near) if b.has("uri") else _chunk(bytes) if i == 0 else PackedByteArray()
		if part.size() < long:
			return [false, data]
		parts.append([data.size(), long])
		part.resize(long + (-long & 3))
		if i == 0:
			data = part
		else:
			data.append_array(part)
	for v: Variant in _list(json, "bufferViews"):
		if not v is Dictionary:
			return [false, data]
		var at := _whole((v as Dictionary).get("buffer"), -1)
		var from := _whole((v as Dictionary).get("byteOffset"))
		var long := _whole((v as Dictionary).get("byteLength"), -1)
		if at < 0 or at >= parts.size() or from < 0 or long < 0 or from + long > int(parts[at][1]):
			return [false, data]
		v["buffer"] = 0
		v["byteOffset"] = int(parts[at][0]) + from
	json["buffers"] = [{"byteLength": data.size()}]
	return [true, data]


## What a name in the file stands for: data written in it, or a file of the pack beside it. Nothing for any other.
static func _named(uri: Variant, near: Callable) -> PackedByteArray:
	if not uri is String:
		return PackedByteArray()
	if str(uri).begins_with("data:"):
		var at := str(uri).find(";base64,")
		return Marshalls.base64_to_raw(str(uri).substr(at + 8)) if at > 0 else PackedByteArray()
	var name := str(uri).uri_decode().trim_prefix("./")
	if not near.is_valid() or name == "" or name.begins_with("/") or name.contains("..") or name.contains(":") or name.contains("\\"):
		return PackedByteArray()
	return near.call(name)


## Whether it can be shown without any other word than those of WORDS; what isn't a list of words is _is_sound()'s to find.
static func _knows(needs: Variant) -> bool:
	return not needs is Array or (needs as Array).all(func(word: Variant) -> bool: return not word is String or WORDS.has(word))


## A material that has its colours only in the way glTF had beside its own gets them as its plain ones. How it shines isn't
## taken over.
static func _take_old_colours(json: Dictionary) -> void:
	for m: Variant in _list(json, "materials"):
		var more: Variant = (m as Dictionary).get("extensions") if m is Dictionary else null
		var old: Variant = (more as Dictionary).get("KHR_materials_pbrSpecularGlossiness") if more is Dictionary else null
		if not old is Dictionary or _rough(m).has("baseColorFactor") or _rough(m).has("baseColorTexture"):
			continue
		m["pbrMetallicRoughness"] = {"metallicFactor": 0.0}
		for pair: Array in [["diffuseFactor", "baseColorFactor"], ["diffuseTexture", "baseColorTexture"]]:
			if (old as Dictionary).has(pair[0]):
				m["pbrMetallicRoughness"][pair[1]] = old[pair[0]]


## The file anew, of nothing but what READ names: Godot isn't to meet anything else that somebody wrote in it.
static func _only(json: Dictionary) -> Dictionary:
	var out: Dictionary = _taken(json, READ)
	out["asset"] = {"version": "2.0"}
	out["images"] = _list(json, "images").map(func(_image: Variant) -> Dictionary: return {"uri": DOT})
	out["textures"] = _textures(json)
	for a: Dictionary in _list(out, "animations"):
		a["channels"] = _list(a, "channels").filter(func(c: Dictionary) -> bool: return MOVES.has(str((c["target"] as Dictionary).get("path"))))
	return out


## Each list of numbers in a view of its own that ends where the list does: Godot copies the whole view for every list it
## reads, and some files have all of their lists in one.
static func _cut(json: Dictionary) -> Dictionary:
	var views := _list(json, "bufferViews")
	var own: Array = []
	for a: Dictionary in _list(json, "accessors"):
		var each := int(BYTES[a["componentType"]]) * int(PARTS[a["type"]])
		if a.has("bufferView"):
			_cut_one(a, a["count"], each, views, own)
		if a.has("sparse"):
			var s: Dictionary = a["sparse"]
			_cut_one(s["indices"], s["count"], BYTES[s["indices"]["componentType"]], views, own)
			_cut_one(s["values"], s["count"], each, views, own)
	json["bufferViews"] = own
	return json


static func _cut_one(a: Dictionary, count: int, each: int, views: Array, own: Array) -> void:
	var at := _start(a, count, each, views)
	var view: Dictionary = (views[a["bufferView"]] as Dictionary).duplicate()
	view["byteOffset"] = at[0]
	view["byteLength"] = int(at[1]) * (count - 1) + each if count > 0 else 0
	a["bufferView"] = own.size()
	a["byteOffset"] = 0
	own.append(view)


## What `value` has of `form` (see READ), null when it isn't that at all. A list keeps its length, as others count in it.
static func _taken(value: Variant, form: Variant) -> Variant:
	if form is int:
		return _plain(value, form)
	if form is Dictionary:
		var out := {}
		if value is Dictionary:
			for key: String in value:
				if form.has(key):
					var one: Variant = _taken(value[key], form[key])
					if one != null:
						out[key] = one
		return out
	if not value is Array:
		return null
	var each: Variant = form[0]
	var all: Array = []
	for v: Variant in value:
		all.append(_taken(v, each))
	return all


static func _plain(value: Variant, form: int) -> Variant:
	if value is float or value is int:
		if form == WHOLE:
			return int(value) if value >= 0 and value < 1e12 else null
		return value if form == NUMBER else null
	if form == NUMBERS and value is Array:
		for v: Variant in value:
			if not (v is float or v is int):
				return null
		return value
	return value if (form == TEXT and value is String) or (form == YES and value is bool) else null


static func _textures(json: Dictionary) -> Array:
	var out: Array = []
	for i in _list(json, "textures").size():
		var image := int(_picture_of(json, {"index": i})[0])
		out.append({"source": image} if image >= 0 else {})
	return out


static func _glb_of(json: Dictionary, data: PackedByteArray) -> PackedByteArray:
	var text := JSON.stringify(json, "", false, true).to_utf8_buffer()
	while text.size() % 4 != 0:
		text.append(32)
	var out := PackedByteArray()
	out.resize(20)
	out.encode_u32(0, 0x46546C67)
	out.encode_u32(4, 2)
	out.encode_u32(8, 28 + text.size() + data.size())
	out.encode_u32(12, text.size())
	out.encode_u32(16, 0x4E4F534A)
	out.append_array(text)
	var at := out.size()
	out.resize(at + 8)
	out.encode_u32(at, data.size())
	out.encode_u32(at + 4, 0x004E4942)
	out.append_array(data)
	return out


static func _list(json: Dictionary, key: String) -> Array:
	return json[key] if json.get(key) is Array else []


static func _whole(value: Variant, fallback := 0) -> int:
	if value == null:
		return fallback
	return int(value) if (value is float or value is int) and value >= 0 and value < 1e12 else -1


## Whether `value` is the number of one of `list`.
static func _in(value: Variant, list: Array) -> bool:
	return _whole(value, -1) >= 0 and _whole(value, -1) < list.size()


## Whether every number in the file stays inside it and it isn't one that asks for gigabytes. Godot's reader trusts some
## of them.
static func _is_sound(json: Dictionary, data: PackedByteArray) -> bool:
	if not json.get("asset") is Dictionary or _list(json, "meshes").is_empty():
		return false
	var needs: Variant = json.get("extensionsRequired", [])
	if not needs is Array or not (needs as Array).all(func(word: Variant) -> bool: return WORDS.has(word)):
		return false
	for key: String in ["nodes", "meshes", "skins", "materials", "textures", "images", "samplers", "scenes", "animations"]:
		if _list(json, key).size() > MAX_NODES:
			return false
	var views := _list(json, "bufferViews")
	var accessors: Array = []  # [count, type, component, where its data starts or -1, the bytes from one to the next, how many a sparse one changes]
	for a: Variant in _list(json, "accessors"):
		var one := _accessor(a, views)
		if one.is_empty():
			return false
		accessors.append(one)
	var corners: Array[int] = []  # of each mesh
	var numbers := _meshes_sound(json, accessors, data, corners)
	if numbers < 0 or not _nodes_sound(json, accessors, corners):
		return false
	var more := _clips_sound(json, accessors, data)
	return more >= 0 and numbers + more <= MAX_NUMBERS


static func _accessor(a: Variant, views: Array) -> Array:
	if not a is Dictionary:
		return []
	var component := _whole((a as Dictionary).get("componentType"))
	var type := str((a as Dictionary).get("type"))
	var count := _whole((a as Dictionary).get("count"), -1)
	if not BYTES.has(component) or not PARTS.has(type) or count < 0:
		return []
	var each := int(BYTES[component]) * int(PARTS[type])
	var out := [count, type, component, -1, each, 0]
	if (a as Dictionary).has("sparse"):
		var s: Variant = a["sparse"]
		var some := _whole((s as Dictionary).get("count"), -1) if s is Dictionary else -1
		out[5] = some
		if some < 0 or some > count or not s.get("indices") is Dictionary or not s.get("values") is Dictionary:
			return []
		if not _whole(s["indices"].get("componentType")) in [5121, 5123, 5125]:
			return []
		if _start(s["indices"], some, int(BYTES[_whole(s["indices"]["componentType"])]), views)[0] < 0 or _start(s["values"], some, each, views)[0] < 0:
			return []
	if not (a as Dictionary).has("bufferView"):
		return out if count <= MAX_ZEROS else []
	var at := _start(a, count, each, views)
	out[3] = at[0]
	out[4] = at[1]
	return out if int(at[0]) >= 0 else []


## How many numbers Godot reads for one: of a sparse one also those that it changes, and which they are.
static func _numbers(a: Array) -> int:
	return int(a[0]) * int(PARTS[a[1]]) + int(a[5]) * (1 + int(PARTS[a[1]]))


## [where `count` things of `each` bytes start in the data, the bytes from one to the next], or -1 when they aren't in it.
static func _start(a: Dictionary, count: int, each: int, views: Array) -> Array:
	var from := _whole(a.get("byteOffset"))
	if not _in(a.get("bufferView"), views) or from < 0:
		return [-1, 0]
	var view: Dictionary = views[_whole(a["bufferView"])]
	var stride := maxi(each, _whole(view.get("byteStride")))
	return [int(view["byteOffset"]) + from, stride] if count == 0 or from + stride * (count - 1) + each <= int(view["byteLength"]) else [-1, 0]


## How many numbers its meshes take, -1 when something is wrong with one. The corners of each go into `sizes`, those of its
## other shapes too: Godot makes a whole copy for each.
static func _meshes_sound(json: Dictionary, accessors: Array, data: PackedByteArray, sizes: Array[int]) -> int:
	var corners := 0
	var numbers := 0
	var largest := {}  # accessor -> its largest index
	for m: Variant in _list(json, "meshes"):
		if not m is Dictionary:
			return -1
		var before := corners
		for p: Variant in _list(m, "primitives"):
			if not p is Dictionary or not (p as Dictionary).get("attributes") is Dictionary or not _in(p["attributes"].get("POSITION"), accessors):
				return -1
			if (p as Dictionary).has("material") and not _in(p["material"], _list(json, "materials")):
				return -1
			if not _bones_sound(p["attributes"], accessors):
				return -1
			var count := int(accessors[_whole(p["attributes"]["POSITION"])][0])
			var targets := _list(p, "targets")
			if targets.size() > MAX_TARGETS:
				return -1
			corners += count * (1 + targets.size()) + A_SURFACE
			for set_of: Variant in [p["attributes"]] + targets:
				if not set_of is Dictionary:
					return -1
				for name: String in set_of:
					if not _in(set_of[name], accessors):
						return -1
					var a: Array = accessors[_whole(set_of[name])]
					var kind := name.get_slice("_", 0)
					# What a shape changes a tangent by has no fourth number.
					var types: Array = ["VEC3"] if kind == "TANGENT" and not is_same(set_of, p["attributes"]) else TYPES.get(kind, [a[1]])
					if int(a[0]) != count or not str(a[1]) in types:
						return -1
					numbers += _numbers(a)
			if (p as Dictionary).has("indices"):
				if not _in(p["indices"], accessors):
					return -1
				var at := _whole(p["indices"])
				numbers += int(accessors[at][0]) * (1 + targets.size())
				if not largest.has(at):
					largest[at] = _largest(accessors[at], data)
				if int(largest[at]) >= count:
					return -1
			if corners > MAX_CORNERS or numbers > MAX_NUMBERS:
				return -1
		sizes.append(corners - before)
	return numbers


## Whether each set of bones has its weights and the one before it. Godot reads the first two and trusts them to agree.
static func _bones_sound(attributes: Dictionary, accessors: Array) -> bool:
	for name: String in attributes:
		var kind := name.get_slice("_", 0)
		if not kind in ["JOINTS", "WEIGHTS"]:
			continue
		var number := name.trim_prefix(kind + "_")
		if number != str(number.to_int()) or number.to_int() < 0 or not attributes.has("JOINTS_" + number) or not attributes.has("WEIGHTS_" + number):
			return false
		if number != "0" and not attributes.has("%s_%d" % [kind, number.to_int() - 1]):
			return false
		if kind == "JOINTS" and (not _in(attributes[name], accessors) or not int(accessors[_whole(attributes[name])][2]) in [5121, 5123]):
			return false
	return true


## The largest corner a list of them names; more than any mesh has when it isn't such a list.
static func _largest(a: Array, data: PackedByteArray) -> int:
	var none := 1 << 40
	var count := int(a[0])
	var from := int(a[3])
	var step := int(a[4])
	if str(a[1]) != "SCALAR" or int(a[5]) > 0 or not int(a[2]) in [5121, 5123, 5125] or count > MAX_CORNERS * 3:
		return none
	var out := -1
	if from < 0:  # nothing but zeros
		return 0 if count > 0 else -1
	if int(a[2]) == 5125 and step == 4:
		for i in data.slice(from, from + count * 4).to_int32_array():
			if i > out:
				out = i
			elif i < 0:
				return none
		return out
	if int(a[2]) == 5123:  # nearly every model
		for at in range(from, from + count * step, step):
			var i := data.decode_u16(at)
			if i > out:
				out = i
		return out
	for i in count:
		var at := from + i * step
		out = maxi(out, data.decode_u32(at) if int(a[2]) == 5125 else data[at])
	return out


static func _nodes_sound(json: Dictionary, accessors: Array, corners: Array[int]) -> bool:
	var nodes := _list(json, "nodes")
	var skins := _list(json, "skins")
	var has_parent := {}
	var shown := 0
	var joints := 0
	for n: Variant in nodes:
		if not n is Dictionary or ((n as Dictionary).has("mesh") and not _in(n["mesh"], corners)) \
				or ((n as Dictionary).has("skin") and (not _in(n["skin"], skins) or not skins[_whole(n["skin"])] is Dictionary)):
			return false
		shown += corners[_whole(n["mesh"])] if (n as Dictionary).has("mesh") else 0
		joints += _list(skins[_whole(n["skin"])], "joints").size() if (n as Dictionary).has("skin") else 0
		if shown > MAX_CORNERS or joints > MAX_JOINTS:
			return false
		for c: Variant in _list(n, "children"):
			if not _in(c, nodes) or has_parent.has(_whole(c)):
				return false
			has_parent[_whole(c)] = true
	for s: Variant in skins:
		joints += _list(s, "joints").size() if s is Dictionary else MAX_JOINTS + 1
		if joints > MAX_JOINTS or not _list(s, "joints").all(func(j: Variant) -> bool: return _in(j, nodes)):
			return false
		if (s as Dictionary).has("inverseBindMatrices") and (not _in(s["inverseBindMatrices"], accessors)
				or str(accessors[_whole(s["inverseBindMatrices"])][1]) != "MAT4" or int(accessors[_whole(s["inverseBindMatrices"])][0]) != _list(s, "joints").size()):
			return false
	for s: Variant in _list(json, "scenes"):
		if not s is Dictionary:
			return false
		var top := {}
		for r: Variant in _list(s, "nodes"):
			if not _in(r, nodes) or has_parent.has(_whole(r)) or top.has(_whole(r)):
				return false
			top[_whole(r)] = true
	if json.has("scene") and not _in(json["scene"], _list(json, "scenes")):
		return false
	# From the top down, each once: those under themselves are never reached.
	var level: Array = range(nodes.size()).filter(func(i: int) -> bool: return not has_parent.has(i))
	var met := 0
	for depth in MAX_DEPTH:
		met += level.size()
		var next: Array = []
		for i: int in level:
			next.append_array(_list(nodes[i], "children").map(func(c: Variant) -> int: return _whole(c)))
		level = next
	return met == nodes.size()


## How many numbers its clips take, -1 when something is wrong with one.
static func _clips_sound(json: Dictionary, accessors: Array, data: PackedByteArray) -> int:
	var numbers := 0
	var steps := 0.0
	var ends := {}  # accessor of times -> the last
	for a: Variant in _list(json, "animations"):
		if not a is Dictionary:
			return -1
		var samplers := _list(a, "samplers")
		var end := 0.0
		var a_frame := 0.0
		for c: Variant in _list(a, "channels"):
			if not c is Dictionary or not (c as Dictionary).get("target") is Dictionary or not _in(c.get("sampler"), samplers) or not samplers[_whole(c["sampler"])] is Dictionary:
				return -1
			var s: Dictionary = samplers[_whole(c["sampler"])]
			var path := str(c["target"].get("path"))
			if not _in(s.get("input"), accessors) or not _in(s.get("output"), accessors):
				return -1
			var times: Array = accessors[_whole(s["input"])]
			var values: Array = accessors[_whole(s["output"])]
			var each := 3 if str(s.get("interpolation")) == "CUBICSPLINE" else 1
			if MOVES.has(path) and (not _in(c["target"].get("node"), _list(json, "nodes")) or str(times[1]) != "SCALAR" or int(times[0]) == 0
					or str(values[1]) != str(MOVES[path]) or int(values[0]) != int(times[0]) * each):
				return -1
			numbers += _numbers(times) + _numbers(values)
			if numbers > MAX_NUMBERS:
				return -1
			if MOVES.has(path):
				var at := _whole(s["input"])
				if not ends.has(at):
					ends[at] = _last_time(times, data)
				if float(ends[at]) < 0.0:
					return -1
				end = maxf(end, ends[at])
				a_frame += STEPS_A_KEY + int(times[0])
		steps += (end * 30.0 + 2.0) * a_frame
		if steps > CLIP_STEPS:
			return -1
	return numbers


## The last of a clip's key times, -1 when they aren't times: in order, from 0 on and not too long.
static func _last_time(a: Array, data: PackedByteArray) -> float:
	if int(a[2]) != 5126 or int(a[5]) > 0:
		return -1.0
	var from := int(a[3])
	if from < 0:  # nothing but zeros
		return 0.0
	var step := int(a[4])
	var last := 0.0
	for i in int(a[0]):
		var t := data.decode_float(from + i * step)
		if not (t >= last and t <= LONGEST_CLIP):  # so that what isn't a number fails too
			return -1.0
		last = t
	return last


## The pictures its materials use, still packed; false when they would take too much. `made`: each material's number -> what
## it is drawn with (_shade()).
static func _collect_pictures(json: Dictionary, data: PackedByteArray, made: Dictionary, near: Callable, into: Array) -> bool:
	var wanted := {}  # image -> [[material, slot], ...]
	var turrets: Array = []
	for i: int in made:
		var m := _said(json, i)
		var rough := _rough(m)
		for to: ShaderMaterial in made[i]:
			_want(json, rough.get("baseColorTexture"), to, "picture", wanted)
			_want(json, rough.get("metallicRoughnessTexture"), to, "rough_picture", wanted)
			# A colour picture given as the bumps too, by mistake, isn't one.
			if _picture_of(json, m.get("normalTexture"))[0] != _picture_of(json, rough.get("baseColorTexture"))[0]:
				_want(json, m.get("normalTexture"), to, "normal_picture", wanted)
			_want(json, m.get("occlusionTexture"), to, "shade_picture", wanted)
			_want(json, m.get("emissiveTexture"), to, "glow_picture", wanted)
			if to.get_shader_parameter("turret") != null and to.resource_name.to_lower() == Look.TURRET_MATERIAL:
				turrets.append(to)
	if not turrets.is_empty() and near.is_valid():
		var mask: PackedByteArray = near.call(Look.TURRET_MASK)
		if not mask.is_empty():
			into.append([mask, turrets.map(func(to: ShaderMaterial) -> Array: return [to, "turret_mask"])])
	var views := _list(json, "bufferViews")
	var images := _list(json, "images")
	var by_place := {}  # where one is -> its uses: several may be the same
	for i: int in wanted:
		if i >= images.size() or not images[i] is Dictionary:
			continue
		var place: Variant = images[i].get("uri")
		if _in(images[i].get("bufferView"), views):
			var view: Dictionary = views[_whole(images[i]["bufferView"])]
			place = Vector2i(int(view["byteOffset"]), int(view["byteLength"]))
		if not by_place.has(place):
			by_place[place] = []
		(by_place[place] as Array).append_array(wanted[i])
	var total := 0
	for place: Variant in by_place:
		var picture := data.slice(place.x, place.x + place.y) if place is Vector2i else _named(place, near)
		total += picture.size() + kept_size(picture, side_for(by_place[place]))
		if total > MAX_PICTURES:
			return false
		if not picture.is_empty():
			into.append([picture, by_place[place]])
	return true


## About the bytes of its meshes, one used twice counted once.
static func _shapes_size(node: Node, met: Dictionary) -> int:
	var out := 0
	if node is MeshInstance3D and (node as MeshInstance3D).mesh is ArrayMesh and not met.has((node as MeshInstance3D).mesh):
		var mesh := (node as MeshInstance3D).mesh as ArrayMesh
		met[mesh] = true
		for i in mesh.get_surface_count():
			out += mesh.surface_get_array_len(i) * 40 + mesh.surface_get_array_index_len(i) * 4
	for c in node.get_children():
		out += _shapes_size(c, met)
	return out


## How large a picture has to be for these [material, slot]: less when it has neither colours nor shapes.
static func side_for(uses: Array) -> int:
	return SMALL_SIDE if uses.all(func(use: Array) -> bool: return str(use[1]) in ["rough_picture", "shade_picture"]) else MAX_SIDE


## The bytes one takes that decode() has made, by the size it says it has.
static func kept_size(data: PackedByteArray, side: int) -> int:
	var size := Catalog._size_said(data) if data.size() >= 32 else Vector2i.ZERO
	var most := maxi(size.x, size.y)
	if mini(size.x, size.y) <= 0 or most > Catalog.MAX_PICTURE:  # isn't opened
		return 0
	if most > side:
		size = Vector2i(maxi(1, size.x * side / most), maxi(1, size.y * side / most))
	return size.x * size.y * 16 / 3  # four a pixel, and its smaller sizes


## One of its pictures, not larger than the view needs; null when it can't be read. On a worker, each its own.
static func decode(data: PackedByteArray, side := MAX_SIDE) -> Image:
	var img := Catalog.picture_from(data)
	if img == null:
		return null
	var most := maxi(img.get_width(), img.get_height())
	while most >= side * 2 and mini(img.get_width(), img.get_height()) > 1:  # by halves: quicker, and smooth
		img.shrink_x2()
		most = maxi(img.get_width(), img.get_height())
	if most > side:
		img.resize(maxi(1, img.get_width() * side / most), maxi(1, img.get_height() * side / most), Image.INTERPOLATE_BILINEAR)
	img.generate_mipmaps()
	return img


static func _want(json: Dictionary, slot: Variant, material: ShaderMaterial, name: String, wanted: Dictionary) -> void:
	var at := _picture_of(json, slot)
	if int(at[0]) < 0:
		return
	if not wanted.has(at[0]):
		wanted[at[0]] = []
	(wanted[at[0]] as Array).append([material, name + ("_crisp" if at[1] and name in ["picture", "rough_picture"] else "")])


## [the image a material's texture shows or -1, whether its pixels are to stay square].
static func _picture_of(json: Dictionary, slot: Variant) -> Array:
	var textures := _list(json, "textures")
	if not slot is Dictionary or not _in((slot as Dictionary).get("index"), textures) or not textures[_whole(slot["index"])] is Dictionary:
		return [-1, false]
	var t: Dictionary = textures[_whole(slot["index"])]
	var image := _whole(t.get("source"), -1)
	if t.get("extensions") is Dictionary and (t["extensions"] as Dictionary).get("EXT_texture_webp") is Dictionary:
		image = _whole(t["extensions"]["EXT_texture_webp"].get("source"), -1)
	var samplers := _list(json, "samplers")
	var crisp := _in(t.get("sampler"), samplers) and samplers[_whole(t["sampler"])] is Dictionary and _whole(samplers[_whole(t["sampler"])].get("magFilter")) == NEAREST
	return [image, crisp]


static func _said(json: Dictionary, material: int) -> Dictionary:
	var said := _list(json, "materials")
	return said[material] if material >= 0 and material < said.size() and said[material] is Dictionary else {}


static func _rough(m: Dictionary) -> Dictionary:
	return m["pbrMetallicRoughness"] if m.get("pbrMetallicRoughness") is Dictionary else {}


## Gives every surface what it is drawn with. A material used by surfaces that carry colours and by others that don't is
## made for each: its number in the file -> [ShaderMaterial, ...]; -1 for surfaces without one.
static func _shade(json: Dictionary, state: GLTFState, file: String, pbr: bool, tint: Color, item: bool) -> Dictionary:
	var out := {}
	var done := {}
	var creature := CREATURES.any(func(w: String) -> bool: return file.get_file().contains(w))
	var meshes: Array = state.meshes
	for i in meshes.size():
		var mesh: ImporterMesh = (meshes[i] as GLTFMesh).mesh if meshes[i] != null else null
		var primitives := _list(_list(json, "meshes")[i], "primitives") if i < _list(json, "meshes").size() else []
		for k in mesh.get_surface_count() if mesh != null else 0:
			var p: Dictionary = primitives[k] if k < primitives.size() else {}
			var number := _whole(p.get("material"), -1)
			var corners: Dictionary = p.get("attributes", {})
			var has := {"parts": not creature and (corners.has("TEXCOORD_4") or corners.has("TEXCOORD_5")),
				"shaded": not creature and corners.has("COLOR_0") and corners.has("TEXCOORD_1")}
			var key := [number, has["parts"], has["shaded"]]
			if not done.has(key):
				var m := _said(json, number)
				has["picture"] = int(_picture_of(json, _rough(m).get("baseColorTexture"))[0]) >= 0
				has["glow_picture"] = int(_picture_of(json, m.get("emissiveTexture"))[0]) >= 0
				var from := mesh.get_surface_material(k) as BaseMaterial3D
				done[key] = Look.material(from if from != null else StandardMaterial3D.new(), file, pbr, tint, has, item)
				if not out.has(number):
					out[number] = []
				(out[number] as Array).append(done[key])
			mesh.set_surface_material(k, done[key])
	return out


## Sets the box of all there is to see of it as it stands now; false when that is nothing.
static func measure(got: Loaded) -> bool:
	var box: Array = [AABB(), false]
	_measure(got.node, Transform3D.IDENTITY, got.arrays, box)
	got.box = box[0]
	return box[1]


static func _measure(node: Node, at: Transform3D, arrays: Dictionary, box: Array) -> void:
	var here := at
	if node is Node3D:
		if not (node as Node3D).visible:
			return
		here = at * (node as Node3D).transform
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		var mi := node as MeshInstance3D
		var bones := Whole.bones_of(mi)
		var one := here * (mi.mesh.get_aabb() if bones.is_empty() or not arrays.has(mi.mesh) else _boned_box(arrays[mi.mesh], bones))
		if one.is_finite() and one.size.length() < 10000.0:
			box[0] = (box[0] as AABB).merge(one) if bool(box[1]) else one
			box[1] = true
	for c in node.get_children():
		_measure(c, here, arrays, box)


## The box of a mesh its bones have moved; every so many corners of a large one, which is near enough.
static func _boned_box(surfaces: Array, bones: Array) -> AABB:
	var lo := Vector3.INF
	var hi := -Vector3.INF
	for a: Array in surfaces:
		var corners: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var which: PackedInt32Array = a[Mesh.ARRAY_BONES] if a[Mesh.ARRAY_BONES] != null else PackedInt32Array()
		var weights: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS] if a[Mesh.ARRAY_WEIGHTS] != null else PackedFloat32Array()
		var per := which.size() / maxi(corners.size(), 1)
		for v in range(0, corners.size(), maxi(corners.size() / BOX_CORNERS, 1)):
			var p := Vector3.ZERO
			var total := 0.0
			for k in range(v * per, v * per + per):
				if weights[k] > 0.0 and which[k] < bones.size():
					p += (bones[which[k]] as Transform3D) * corners[v] * weights[k]
					total += weights[k]
			p = corners[v] if total <= 0.0 else p / total
			lo = lo.min(p)
			hi = hi.max(p)
	return AABB(lo, hi - lo) if lo.x <= hi.x else AABB()
