extends RefCounted
## How far the worlds are, for the Worlds page: what Zenith noted of each (world_facts.gd), and the pictures of their science
## packs, from the player's own Factorio and kept in memory only. Read on a worker, again only when a file changed.

const Installs := preload("res://scripts/core/installs.gd")
const Pictures := preload("res://scripts/core/factorio_pictures.gd")
const WorldFacts := preload("res://scripts/core/world_facts.gd")

const PLACES := ["base/graphics/icons/", "space-age/graphics/icons/"]
const SIDE := 48  # pixels
const MOST := 200  # pictures

signal changed

var app: Object
var _noted := {}  # a world's mark -> [the stamp of Zenith's file, what is in it]
var _icons := {}  # a pack -> Texture2D, or null without one
var _want: Array = []
var _looking := false


func _init(a: Object) -> void:
	app = a


## Zenith may write its files at any time: called each time the list is looked at.
func look(marks: Array) -> void:
	_want = marks
	if _looking:
		return
	_looking = true
	while not _want.is_empty():
		var now := _want
		_want = []
		var stamps := {}
		for mark: String in now:
			if mark != "":
				stamps[mark] = str(_noted[mark][0]) if _noted.has(mark) else ""
		var factorio: Object = app.get("factorio")
		var got: Array = await Installs.on_worker(_read.bind(stamps, _icons.keys(), str(factorio.call("data_dir")) if factorio != null else ""))
		var other := false
		for mark: String in got[0]:
			other = other or facts(mark) != got[0][mark][1]
			_noted[mark] = got[0][mark]
		for pack: String in got[1]:
			_icons[pack] = ImageTexture.create_from_image(got[1][pack] as Image) if got[1][pack] is Image else null
		if other:
			changed.emit()
	_looking = false


## [mark -> its file as it is now, of those that changed; pack -> Image or null, of those not in `have`]
static func _read(stamps: Dictionary, have: Array, data: String) -> Array:
	var noted := {}
	var icons := {}
	var pictures := Pictures.new(data)
	for mark: String in stamps:
		var got := WorldFacts.if_changed(mark, stamps[mark])
		if got.is_empty():
			continue
		noted[mark] = got
		for pack: Array in (got[1] as Dictionary).get("science", []):
			if not have.has(pack[0]) and not icons.has(pack[0]) and have.size() + icons.size() < MOST:
				icons[pack[0]] = _icon(pictures, pack[0])
	return [noted, icons]


## A mod's packs have none: their pictures are in its zip, under any name.
static func _icon(pictures: Pictures, pack: String) -> Image:
	if RegEx.create_from_string("^[A-Za-z0-9_-]+$").search(pack) == null:
		return null
	for place: String in PLACES:
		var image := pictures.icon([[place + pack + ".png", 64, null, null, null]], SIDE)
		if image != null:
			image.generate_mipmaps()
			return image
	return null


func facts(mark: String) -> Dictionary:
	return _noted[mark][1] if _noted.has(mark) else {}


## The packs of a world that have a picture: [{name, icon, done}], in Factorio's order.
func packs(noted: Dictionary) -> Array:
	var out: Array = []
	for pack: Array in noted.get("science", []):
		if _icons.get(pack[0]) != null:
			out.append({"name": pack[1], "icon": _icons[pack[0]], "done": pack[2]})
	return out
