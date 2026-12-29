extends RefCounted
## The names and pictures of Factorio's things, read from the player's own install when the model viewer asks for them
## and kept in memory only. Zenith has its own reader (client/scripts/world/locale_names.gd, item_icons.gd,
## terrain_textures.gd); this one is for the launcher's small pictures. Everything here is for a worker.

const Names := preload("res://scripts/core/model_names.gd")

const MODS := ["base", "space-age", "quality", "elevated-rails", "recycler"]
const SECTIONS := {
	"models": ["entity-name", "item-name"],
	"items": ["item-name", "entity-name", "equipment-name", "fluid-name"],
	"tiles": ["tile-name", "item-name", "entity-name"],
	"decor": ["decorative-name", "entity-name", "item-name"],
	"entity": ["entity-name", "item-name"],
	"recipe": ["recipe-name", "item-name", "fluid-name", "entity-name"],
	"technology": ["technology-name"],
}
const TILE := 64  # pixels of a ground tile
## Where a template sheet's 1x1, 2x2 and 4x4 pieces start, and what makes a sheet one.
const TWO_BY_TWO := 128
const SHEET_HIGH := 320 + 4 * TILE
const LARGEST_FILE := 8192  # pixels a side
const SMALLEST_SIDE := 1
const LARGEST_SIDE := 512

var data := ""
var _texts := {}  # section -> key -> text


## `folder`: Factorio's data folder, "" without an install.
func _init(folder: String) -> void:
	data = folder


## The name of something on a tab, tidied from its prototype name when the install has none.
func name_of(tab: String, key: String) -> String:
	if _texts.is_empty():
		_read_texts()
	var proto := key.get_file()
	var kind := key.get_base_dir() if tab == "icons" else ""
	var shown := ""
	for section: String in SECTIONS.get(tab if tab != "icons" else kind, SECTIONS["items"]):
		shown = str((_texts.get(section, {}) as Dictionary).get(proto, ""))
		if shown != "":
			break
	if shown == "" and kind == "technology" and proto.contains("-"):
		shown = str((_texts.get("technology-name", {}) as Dictionary).get(proto.substr(0, proto.rfind("-")), ""))
	if shown == "" or shown.contains("__"):
		shown = Names.tidy(proto)
	return shown + (" (%s)" % kind.replace("-", " ") if kind != "" else "")


func _read_texts() -> void:
	_texts["read"] = {}
	if data == "":
		return
	for mod: String in MODS:
		var dir := data.path_join(mod).path_join("locale/en")
		if not DirAccess.dir_exists_absolute(dir):
			continue
		for f in DirAccess.get_files_at(dir):
			if f.ends_with(".cfg"):
				_read_cfg(FileAccess.get_file_as_string(dir.path_join(f)))


func _read_cfg(text: String) -> void:
	var into := {}
	for line in text.split("\n"):
		if line.begins_with("["):
			var section := line.strip_edges().trim_prefix("[").trim_suffix("]")
			if not section.ends_with("-name"):
				into = {}
				continue
			if not _texts.has(section):
				_texts[section] = {}
			into = _texts[section]
			continue
		var at := line.find("=")
		if at > 0:
			into[line.substr(0, at)] = line.substr(at + 1).strip_edges()


## Factorio's path ("base/graphics/x.png" or "__base__/graphics/x.png") as a picture, or null. A pack can name one, so
## what is opened is looked at, not what was said: nothing outside the data folder.
func file_picture(path: String) -> Image:
	path = path.replace("__", "")
	for part in path.split("/"):
		if part == "" or part[0] in ". " or part.right(1) in ". " or part.contains(":") or part.contains("\\"):
			return null
	var file := data.path_join(path)
	if data == "" or not FileAccess.file_exists(file):
		return null
	var img := Image.new()
	var bytes := FileAccess.get_file_as_bytes(file)
	if bytes.size() < 32 or bytes[0] != 0x89 or maxi(_number(bytes, 16), _number(bytes, 20)) > LARGEST_FILE or img.load_png_from_buffer(bytes) != OK:
		return null
	img.convert(Image.FORMAT_RGBA8)
	return img


static func _number(bytes: PackedByteArray, at: int) -> int:
	return bytes[at] << 24 | bytes[at + 1] << 16 | bytes[at + 2] << 8 | bytes[at + 3]


## An icon from its layers ([file, size, tint, scale, shift], Zenith's list), `side` pixels square; null without one.
func icon(layers: Array, side: int) -> Image:
	var out: Image = null
	var unit := 0.0
	for layer: Variant in layers:
		if not layer is Array or (layer as Array).size() < 5:
			return out
		var size := clampi(int(layer[1]), SMALLEST_SIDE, LARGEST_SIDE)
		var img := file_picture(str(layer[0]))
		if img == null:
			return out
		var there := mini(size, img.get_height())
		if img.get_width() != there or img.get_height() != there:
			img = img.get_region(Rect2i(0, 0, there, there))  # its smaller copies lie to the right of it
		var scale := float(layer[3]) if layer[3] != null else 32.0 / size
		if out == null:
			unit = side / (size * scale)
			if layers.size() == 1 and layer[2] == null:
				img.resize(side, side, Image.INTERPOLATE_LANCZOS)
				return img
			out = Image.create(side, side, false, Image.FORMAT_RGBA8)
		var wide := clampi(roundi(size * scale * unit), 1, side * 2)
		img.resize(wide, wide, Image.INTERPOLATE_LANCZOS)
		if layer[2] is Array and (layer[2] as Array).size() >= 4:
			_tint(img, Color(float(layer[2][0]), float(layer[2][1]), float(layer[2][2]), float(layer[2][3])))
		var shift := Vector2(float(layer[4][0]), float(layer[4][1])) if layer[4] is Array and (layer[4] as Array).size() >= 2 else Vector2.ZERO
		out.blend_rect(img, Rect2i(0, 0, wide, wide), Vector2i(roundi((side - wide) * 0.5 + shift.x * unit), roundi((side - wide) * 0.5 + shift.y * unit)))
	return out


static func _tint(img: Image, by: Color) -> void:
	for y in img.get_height():
		for x in img.get_width():
			img.set_pixel(x, y, img.get_pixel(x, y) * by)


## A decorative from its first picture ([file, x, y, width, height, ...]).
func decorative(entry: Variant) -> Image:
	if not entry is Dictionary or not (entry as Dictionary).get("pics") is Array:
		return null
	for pic: Variant in entry["pics"]:
		if not pic is Array or (pic as Array).size() < 5:
			continue
		var img := file_picture(str(pic[0]))
		if img == null:
			continue
		var part := Rect2i(int(pic[1]), int(pic[2]), int(pic[3]), int(pic[4])).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
		if part.has_area():
			return img.get_region(part)
	return null


# --- ground tiles -----------------------------------------------------------------------------------------------------

## The install's ground tiles and the picture each is laid with: name -> [file, count]. `count` 0: a sheet of pieces.
func tile_list() -> Dictionary:
	var out := {}
	if data == "":
		return out
	var files := PackedStringArray([data.path_join("base/prototypes/tile/tiles.lua")])
	var more := data.path_join("space-age/prototypes/tile")
	if DirAccess.dir_exists_absolute(more):
		for f in DirAccess.get_files_at(more):
			if f.ends_with(".lua"):
				files.append(more.path_join(f))
	var name_is := RegEx.create_from_string("(?m)^\\s*name\\s*=\\s*\"([^\"]+)\"")
	var copy := RegEx.create_from_string("local\\s+(\\w+)\\s*=\\s*table\\.deepcopy\\(\\s*data\\.raw\\.tile\\[\"([^\"]+)\"\\]\\s*\\)")
	var icy := RegEx.create_from_string("(?m)^frozen_concrete\\(\\s*\"([^\"]+)\"")
	var copies: Array = []
	var frozen: Array = []
	for path in files:
		if not FileAccess.file_exists(path):
			continue
		var text := FileAccess.get_file_as_string(path)
		var found := name_is.search_all(text)
		for i in found.size():
			var from := found[i].get_start()
			var to := found[i + 1].get_start() if i + 1 < found.size() else text.length()
			var block := text.substr(from, to - from)
			var name := found[i].get_string(1)
			if out.has(name) or not block.contains("variants"):
				continue
			var picture := _tile_picture(block)
			if not picture.is_empty() and str(picture[0]).ends_with(".png"):
				out[name] = picture
		for m in icy.search_all(text):
			frozen.append(m.get_string(1))
		for m in copy.search_all(text):
			var named := RegEx.create_from_string("\\b%s\\.name\\s*=\\s*\"([^\"]+)\"" % m.get_string(1)).search(text)
			if named != null:
				copies.append([named.get_string(1), m.get_string(2)])
	for c: Array in copies:
		if out.has(c[1]) and not out.has(c[0]):
			out[c[0]] = out[c[1]]
	for floor_name: String in frozen:  # Aquilo's floors: made by a function, each with a picture of its own name
		var name := "frozen-" + floor_name
		if out.has(floor_name) and not out.has(name):
			out[name] = ["__space-age__/graphics/terrain/aquilo/%s.png" % name, 8]
	return out


static func _tile_picture(block: String) -> Array:
	var laid := RegEx.create_from_string("material_background\\s*=\\s*\\{[^}]*?picture\\s*=\\s*\"([^\"]+)\"[^}]*?count\\s*=\\s*(\\d+)").search(block)
	if laid != null:
		return [laid.get_string(1), maxi(1, int(laid.get_string(2)))]
	laid = RegEx.create_from_string("material_background\\s*\\(\\s*\"([^\"]+)\"\\s*,\\s*(\\d+)").search(block)
	if laid != null:
		return [laid.get_string(1), maxi(1, int(laid.get_string(2)))]
	var pieces := RegEx.create_from_string("\\w*template\\w*\\(\\s*\"([^\"]+)\"").search(block)
	if pieces == null:
		pieces = RegEx.create_from_string("picture\\s*=\\s*\"([^\"]+)\"").search(block)
	return [pieces.get_string(1), 0] if pieces != null else []


func tile(entry: Array) -> Image:
	var img := file_picture(str(entry[0])) if entry.size() >= 2 else null
	return cut_tile(img, int(entry[1])) if img != null else null


## One piece of a ground picture: the first of `count` side by side, a template sheet's 2x2 piece, else its middle.
static func cut_tile(img: Image, count: int) -> Image:
	var size := img.get_size()
	if count > 1 and size.x / count > 0:
		return img.get_region(Rect2i(0, 0, mini(size.x / count, size.y), mini(size.x / count, size.y)))
	if size.y == SHEET_HIGH and size.x >= 16 * TILE:
		return img.get_region(Rect2i(0, TWO_BY_TWO, 2 * TILE, 2 * TILE))
	return square(img)


## The middle square of a picture that isn't one.
static func square(img: Image) -> Image:
	var side := mini(img.get_width(), img.get_height())
	if img.get_width() == img.get_height():
		return img
	return img.get_region(Rect2i((img.get_width() - side) / 2, (img.get_height() - side) / 2, side, side))


## Not larger than `side`, its shape kept.
static func fit(img: Image, side: int) -> Image:
	var most := maxi(img.get_width(), img.get_height())
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	if most > side:
		img.resize(maxi(1, img.get_width() * side / most), maxi(1, img.get_height() * side / most), Image.INTERPOLATE_LANCZOS)
	return img
