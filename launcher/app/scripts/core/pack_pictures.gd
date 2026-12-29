extends RefCounted
## The pictures of whole packs, by Zenith's rules (client/scripts/menu/model_packs_window.gd pack_texture and
## pack_icon_model): the pack's own one, else one of its ground textures or decoratives when it has no models, else the
## model it names or its first, which ui/pack_pictures.gd draws.
##
## All of it on a worker. What was found is kept in the cache folder for the next start, but never a picture out of
## Factorio's own folder.

const Catalog := preload("res://scripts/core/model_catalog.gd")
const Pictures := preload("res://scripts/core/factorio_pictures.gd")
const Icons := preload("res://scripts/ui/model_icons.gd")
const Paths := preload("res://scripts/core/paths.gd")
const Pck := preload("res://scripts/core/pck.gd")

const SIDE := 128  # pixels, of what is kept
const KEPT := 60  # files at most
const LIKE := "2"  # another number when they are made in another way
const LEAST := 1.6  # contrast to what is behind it (WCAG's), under which a model can't be made out in a small picture


## What is known of each pack of core/packs.gd's list: {catalog (null when it wasn't needed), packs: id -> {stamp, picture
## (null without one), model (to be drawn, "" for none)}}. `have`: the stamps whose picture is there already.
static func look(all: Array, dir: String, data: String, have: Dictionary) -> Dictionary:
	var pck := Pck.find(dir) if dir != "" else ""
	var out := {}
	var missing: Array = []
	for p: Dictionary in all:
		if str(p["problem"]) != "":
			continue  # nothing of a pack that Zenith refuses is read
		var known := {"stamp": Catalog.stamp(p, pck) + "|" + data, "picture": null, "model": ""}
		out[str(p["id"])] = known
		if have.has(known["stamp"]):
			continue
		known["picture"] = _kept(known["stamp"])
		if known["picture"] == null:
			missing.append(p)
	if missing.is_empty():
		return {"catalog": null, "packs": out}
	var c := Catalog.new()
	c.build(missing, dir, data)
	for p: Dictionary in missing:
		var id := str(p["id"])
		var known: Dictionary = out[id]
		known["picture"] = own(c, id)
		if known["picture"] == null:
			known["model"] = model(c, id)
		elif not Array(c.pack(id)["pictures"]).any(func(file: String) -> bool: return file.begins_with("factorio:")):
			keep(known["stamp"], known["picture"])
	return {"catalog": c, "packs": out}


## The picture a pack has without a model being drawn, or null.
static func own(c: Catalog, id: String) -> Image:
	var p := c.pack(id)
	for file: String in p["pictures"]:
		var img: Image = c.factorio.file_picture(file.trim_prefix("factorio:")) if file.begins_with("factorio:") else c.picture(p, file)
		if img != null:
			return Pictures.fit(img, SIDE)
	if (p["models"] as Dictionary).is_empty():
		for tab: String in ["tiles", "decor", "icons"]:
			for key: String in c.names_on(id, tab).slice(0, 5):
				var img := Icons.picture(c, id, tab, key, SIDE)
				if img != null:
					return Pictures.fit(img, SIDE)
	return null


## The model that stands for a pack.
static func model(c: Catalog, id: String) -> String:
	var names: Array = (c.pack(id)["models"] as Dictionary).keys()
	var said := str((c.pack(id)["info"] as Dictionary).get("icon", "")).to_lower()
	names.sort()
	return "" if names.is_empty() or id == Catalog.FACTORIO else said if names.has(said) else str(names[0])


## For a model that couldn't be drawn: the pack's own icon of it, else Factorio's; null without one.
static func instead(c: Catalog, id: String, name: String) -> Image:
	var img := Icons.picture(c, id, "icons", name, SIDE)
	if img == null:
		img = Icons.picture(c, id, "models", name, SIDE)
	return Pictures.fit(img, SIDE) if img != null else null


## Whether the model in a picture is hardly lighter or darker than what is behind it, all of it taken together.
static func is_dark(img: Image) -> bool:
	if img.is_empty():
		return false
	var few := Pictures.fit(img.duplicate() as Image, 64)
	var behind := few.get_pixel(0, 0)
	var ground := behind.srgb_to_linear().get_luminance() + 0.05
	var sum := 0.0
	var count := 0
	for y in few.get_height():
		for x in few.get_width():
			var c := few.get_pixel(x, y)
			if absf(c.r - behind.r) + absf(c.g - behind.g) + absf(c.b - behind.b) < 0.03:
				continue
			var light := c.srgb_to_linear().get_luminance() + 0.05
			sum += maxf(light, ground) / minf(light, ground)
			count += 1
	return count > 0 and sum / count < LEAST


## The picture of a drawn model, as it is kept; null for one with nothing on it.
static func drawn(stamp: String, img: Image) -> Image:
	var out := Pictures.fit(img, SIDE)
	var few := out.duplicate() as Image
	few.resize(16, 16, Image.INTERPOLATE_TRILINEAR)
	for i in 256:
		var a := few.get_pixel(i % 16, i / 16)
		var b := few.get_pixel(0, 0)
		if absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b) > 0.06:
			keep(stamp, out)
			return out
	return null


# --- the cache --------------------------------------------------------------------------------------------------------

static func _folder() -> String:
	return Paths.cache_dir().path_join("pack-pictures")


static func _file(stamp: String) -> String:
	return _folder().path_join((LIKE + stamp).sha256_text().left(32) + ".png")


static func _kept(stamp: String) -> Image:
	var file := _file(stamp)
	return Catalog.picture_from(FileAccess.get_file_as_bytes(file)) if FileAccess.file_exists(file) else null


static func keep(stamp: String, img: Image) -> void:
	DirAccess.make_dir_recursive_absolute(_folder())
	var files := Array(DirAccess.get_files_at(_folder())).map(func(f: String) -> String: return _folder().path_join(f))
	if files.size() >= KEPT:
		files.sort_custom(func(a: String, b: String) -> bool: return FileAccess.get_modified_time(a) < FileAccess.get_modified_time(b))
		for f: String in files.slice(0, files.size() - KEPT + 1):
			DirAccess.remove_absolute(f)
	img.save_png(_file(stamp))
