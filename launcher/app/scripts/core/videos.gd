extends RefCounted
## The videos of Zenith's YouTube playlist, for the News page. The list is YouTube's public feed of the playlist, asked
## for only while News is open and kept in the cache folder; the launcher comes with the list as it was when it was built
## (data/videos.json, made by launcher/tools/videos.py). Nothing here is loaded before News is opened (news.gd).
##
## The feed can be out for days, for every channel there is. YouTube's oEmbed, which names one page at a time, stands in for
## it: the playlist's picture is its first video's, the newest one here, and asked for that video it gives the title.
##
## A video's picture is asked from YouTube's picture host by its id, never by an address out of the feed.

signal changed

const Content := preload("res://scripts/core/content.gd")
const Paths := preload("res://scripts/core/paths.gd")

const PLAYLIST := "PLIeMD8ucrkUA"
const FEED := "https://www.youtube.com/feeds/videos.xml?playlist_id=" + PLAYLIST
const NAMES := "https://www.youtube.com/oembed?format=json&url="
const PICTURE := "https://i.ytimg.com/vi/%s/hqdefault.jpg"
const SHIPPED := "res://data/videos.json"
const FEED_HOLDS := 15  # YouTube's feed never has more: with fewer, it is the whole playlist
const MOST := 200
const MAX_FEED := 2 * 1024 * 1024
const MAX_PICTURE := 1024 * 1024
const AGAIN := 30 * 60  # seconds before News asks again on its own
const AGAIN_FAILED := 5 * 60  # and when YouTube didn't answer
const MAX_NAME := 64 * 1024
const OLD := 3 * 24 * 60 * 60  # seconds without an answer after which newer videos are likely missing
const SHAPE := Vector2i(480, 270)  # a picture's middle: YouTube puts black bars over and under it

var app: Node
var _list: Array = []
var _asked := 0
var _failed := 0  # when YouTube last didn't answer, and
var _problem := ""  # what it said
var _missing := {}  # ids of pictures that couldn't be had: asked for again only when the player asks
var _pictures := {}  # id -> its texture
var _blank: Texture2D


func setup(a: Node) -> void:
	app = a
	var shipped := _read(SHIPPED)
	var kept := _read(_file())
	var newest := kept if int(kept.get("asked", 0)) >= int(shipped.get("asked", 0)) else shipped
	_list = newest.get("videos", [])
	_asked = int(kept.get("asked", 0))


## Whether YouTube has ever answered on this computer.
func asked_before() -> bool:
	return _asked > 0


## [{id, title, about, published (unix)}], newest first.
func list() -> Array:
	return _list


static func url(id: String) -> String:
	return "https://www.youtube.com/watch?v=%s&list=%s" % [id, PLAYLIST]


## Asks YouTube again; "" or what went wrong. `manual`: the player pressed the button.
func refresh(manual := false) -> String:
	var net: Object = app.get("net")
	if net == null or not bool(net.call("allowed", manual)):
		return "offline"
	var now := int(Time.get_unix_time_from_system())
	if not manual and absi(now - _asked) < AGAIN:
		return ""
	if not manual and absi(now - _failed) < AGAIN_FAILED:
		return _problem
	if manual:
		_missing.clear()
	var r: Dictionary = await net.call("fetch", FEED, manual, "", MAX_FEED)
	var found := parse(r["body"]) if str(r["error"]) == "" else []
	if found.is_empty():
		_failed = now
		_problem = "" if await _ask_newest(manual, now) else str(r["error"]) if str(r["error"]) != "" else "the answer isn't a list of videos"
		return _problem
	_failed = 0
	if found.size() >= FEED_HOLDS:  # older ones it no longer names stay
		var ids := found.map(func(v: Dictionary) -> String: return str(v["id"]))
		found.append_array(_list.filter(func(v: Dictionary) -> bool: return not ids.has(str(v["id"]))))
	_take(found, now)
	return ""


func _take(found: Array, now: int) -> void:
	_sort(found)
	_asked = now
	var other := JSON.stringify(found) != JSON.stringify(_list)
	_list = found
	_write()
	if other:
		changed.emit()


## Is the list likely to miss videos, because YouTube hasn't answered for days?
func is_old() -> bool:
	return int(Time.get_unix_time_from_system()) - _asked > OLD


## Without the feed: makes sure that the playlist's newest video is in the list; false when YouTube can't be asked that
## either. The day of one it adds is the day it was found, until the feed gives the real one.
func _ask_newest(manual: bool, now: int) -> bool:
	var playlist := await _name("https://www.youtube.com/playlist?list=" + PLAYLIST, manual)
	var picture := RegEx.create_from_string("^https://i\\.ytimg\\.com/vi/([A-Za-z0-9_-]{11})/").search(str(playlist.get("thumbnail_url", "")))
	if picture == null:
		return false
	var id := picture.get_string(1)
	if _list.any(func(v: Dictionary) -> bool: return str(v["id"]) == id):
		_take(_list.duplicate(), now)
		return true
	var video := await _name("https://www.youtube.com/watch?v=" + id, manual)
	if not video.get("title") is String or str(video["title"]) == "":
		return false
	var found := _list.duplicate()
	found.append(clean({"id": id, "title": video["title"], "published": now}))
	_take(found.slice(-MOST), now)
	return true


## What oEmbed says about a page of YouTube, or {}. An older answer doesn't count: it can't know of a new video.
func _name(page: String, manual: bool) -> Dictionary:
	var r: Dictionary = await (app.get("net") as Object).call("fetch", NAMES + page.uri_encode(), manual, "", MAX_NAME)
	return Content.parse((r["body"] as PackedByteArray).get_string_from_utf8()) if str(r["error"]) == "" else {}


# --- the list ------------------------------------------------------------------------------------------------------

## The entries of a feed, or [] when it isn't one.
static func parse(xml: PackedByteArray) -> Array:
	var out: Array = []
	var p := XMLParser.new()
	if xml.is_empty() or p.open_buffer(xml) != OK:
		return out
	var entry := {}
	var inside := false
	var field := ""
	while p.read() == OK and out.size() < MOST:
		match p.get_node_type():
			XMLParser.NODE_ELEMENT:
				var name := p.get_node_name()
				if name == "entry":
					inside = true
					entry = {}
				field = str({"yt:videoId": "id", "title": "title", "published": "published", "media:description": "about"}.get(name, "")) if inside else ""
			XMLParser.NODE_TEXT:
				if field != "" and not entry.has(field):
					entry[field] = p.get_node_data()
			XMLParser.NODE_ELEMENT_END:
				field = ""
				if p.get_node_name() == "entry":
					inside = false
					var video := clean(entry)
					if not video.is_empty() and not out.any(func(v: Dictionary) -> bool: return v["id"] == video["id"]):
						out.append(video)
	_sort(out)
	return out


## A video with only what it may have, or {} when it isn't one.
static func clean(entry: Dictionary) -> Dictionary:
	var id := str(entry.get("id", ""))
	if RegEx.create_from_string("^[A-Za-z0-9_-]{11}\\z").search(id) == null:
		return {}
	var title := " ".join(str(entry.get("title", "")).strip_escapes().split(" ", false)).left(200)
	var published: Variant = entry.get("published", 0)
	if published is String:
		var day := str(published).left(19)
		published = Time.get_unix_time_from_datetime_string(day) if RegEx.create_from_string("^\\d{4}-\\d\\d-\\d\\dT\\d\\d:\\d\\d:\\d\\d$").search(day) != null else 0
	return {"id": id, "title": title if title != "" else "A video", "about": str(entry.get("about", "")).replace("\r", "").strip_edges().left(5000),
		"published": maxi(int(published), 0) if published is int or published is float else 0}


static func _sort(videos: Array) -> void:
	videos.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["published"]) > int(b["published"]) if int(a["published"]) != int(b["published"]) else str(a["id"]) > str(b["id"]))


static func _file() -> String:
	return Paths.cache_dir().path_join("videos.json")


static func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		return {}
	var data: Dictionary = json.data
	var videos: Array = []
	if data.get("videos") is Array and str(data.get("playlist", "")) == PLAYLIST:
		for v: Variant in (data["videos"] as Array).slice(0, MOST):
			var video := clean(v) if v is Dictionary else {}
			if not video.is_empty():
				videos.append(video)
	var asked: Variant = data.get("asked", 0)
	return {"asked": int(asked) if asked is float or asked is int else 0, "videos": videos} if not videos.is_empty() else {}


func _write() -> void:
	DirAccess.make_dir_recursive_absolute(_file().get_base_dir())
	var f := FileAccess.open(_file(), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"playlist": PLAYLIST, "asked": _asked, "videos": _list}, " "))


# --- the pictures --------------------------------------------------------------------------------------------------

## A video's picture if it is here already, else the dark one with the play mark.
func picture_now(id: String) -> Texture2D:
	if _pictures.has(id):
		return _pictures[id]
	if _blank == null:
		var image := Image.create_empty(SHAPE.x, SHAPE.y, false, Image.FORMAT_RGB8)
		image.fill(Color("1b1b1b"))
		_mark(image)
		_blank = ImageTexture.create_from_image(image)
	return _blank


func has_picture(id: String) -> bool:
	return _pictures.has(id)


## Fetches a video's picture; false when there is none, or none is kept and nothing may be asked (`manual` false).
func load_picture(id: String, manual := false) -> bool:
	if _pictures.has(id):
		return true
	var net: Object = app.get("net")
	if net == null:
		return false
	var address := PICTURE % id
	var body: PackedByteArray = net.call("kept_body", address)  # it doesn't change: a kept one isn't asked for again
	if body.is_empty() and not _missing.has(id):
		var r: Dictionary = await net.call("fetch", address, manual, "", MAX_PICTURE)
		body = r["body"] if bool(r["ok"]) else PackedByteArray()
		if body.is_empty() and bool(net.call("allowed", manual)):
			_missing[id] = true
	if body.is_empty():
		return false
	var image: Variant = await Content.off_thread(app, func() -> Variant: return decode(body))
	if not image is Image:
		return false
	_pictures[id] = ImageTexture.create_from_image(image)
	return true


## The middle of a picture with the play mark on it, or null when it isn't a JPEG of a sane size.
static func decode(body: PackedByteArray) -> Variant:
	if body.slice(0, 3) != PackedByteArray([0xFF, 0xD8, 0xFF]):
		return null
	var image := Image.new()
	if image.load_jpg_from_buffer(body) != OK or image.get_width() < 64 or image.get_height() < 36 or image.get_width() > 2000 or image.get_height() > 2000:
		return null
	var high := mini(image.get_height(), roundi(image.get_width() * 9.0 / 16.0))
	image = image.get_region(Rect2i(0, (image.get_height() - high) / 2, image.get_width(), high))
	image.convert(Image.FORMAT_RGB8)
	image.resize(SHAPE.x, SHAPE.y, Image.INTERPOLATE_BILINEAR)
	_mark(image)
	image.generate_mipmaps()
	return image


## The play mark in the middle: these are videos, not pictures.
static func _mark(image: Image) -> void:
	var middle := SHAPE / 2
	image.fill_rect(Rect2i(middle - Vector2i(42, 30), Vector2i(84, 60)), Color("101010"))
	for y in range(-18, 19):
		image.fill_rect(Rect2i(middle + Vector2i(-13, y), Vector2i(maxi(1, 32 - absi(y) * 32 / 18), 1)), Color("f0f0f0"))
