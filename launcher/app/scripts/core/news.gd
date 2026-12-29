extends RefCounted
## News: Zenith's releases with their notes, the short items of the catalogue, and the videos of Zenith's playlist, newest
## first. They come from the parts that fetch them (releases.gd, catalog.gd, videos.gd); this one only puts them together
## and knows what the player has seen.

signal changed

var app: Object
var videos: Object  # videos.gd, once open_videos() was called: the launcher's start has no use for it


func setup(a: Object) -> void:
	app = a
	for part: String in ["releases", "catalog"]:
		var o: Object = app.get(part)
		if o != null and o.has_signal("changed"):
			o.connect("changed", func() -> void: changed.emit())


## The videos with the rest from now on. The News page calls it when it is opened.
func open_videos() -> Object:
	if videos == null:
		videos = (load("res://scripts/core/videos.gd") as GDScript).new()
		videos.call("setup", app)
		videos.connect("changed", func() -> void: changed.emit())
	return videos


## [{id, kind: "release" | "news" | "video", title, body, published (unix), url, version; a video's `video`: its id}]
func items() -> Array:
	var out: Array = []
	var releases: Object = app.get("releases")
	if releases != null:
		for r: Dictionary in releases.call("list"):
			var version := str(r.get("version", ""))
			var title := str(r.get("title", ""))
			out.append({"id": "release-" + version, "kind": "release", "title": title if title != "" else "Zenith " + version,
				"body": str(r.get("notes", "")), "published": _unix(r.get("published", 0)), "url": str(r.get("url", "")), "version": version})
	var catalog: Object = app.get("catalog")
	if catalog != null:
		for n: Dictionary in catalog.call("news"):
			out.append({"id": "news-" + str(n.get("id", "")), "kind": "news", "title": str(n.get("title", "")),
				"body": str(n.get("body", "")), "published": _unix(n.get("published", 0)), "url": str(n.get("url", "")), "version": ""})
	if videos != null:
		for v: Dictionary in videos.call("list"):
			out.append({"id": "video-" + str(v["id"]), "kind": "video", "title": str(v["title"]), "body": str(v["about"]),
				"published": int(v["published"]), "url": str(videos.call("url", v["id"])), "version": "", "video": str(v["id"])})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["published"]) > int(b["published"]) if int(a["published"]) != int(b["published"]) else str(a["id"]) > str(b["id"]))
	return out


## A time as seconds, or as GitHub and the catalogue write it ("2026-12-19T22:56:57Z", "2026-12-19").
static func _unix(value: Variant) -> int:
	if value is String:
		return int(value) if str(value).is_valid_int() else int(Time.get_unix_time_from_datetime_string(str(value).trim_suffix("Z"))) if str(value) != "" else 0
	return int(value) if value is int or value is float else 0


## Asks for the releases and the catalogue again; "" or what went wrong. `manual`: the player pressed the button. The videos
## are YouTube's, asked for on their own (videos.gd refresh()), so one slow answer doesn't hold up the other.
func refresh(manual := false) -> String:
	var problem := ""
	for part: String in ["releases", "catalog"]:
		var o: Object = app.get(part)
		if o == null:
			continue
		var r: Variant = await o.call("refresh", manual)
		if r is String and str(r) != "" and problem == "":
			problem = str(r)
	changed.emit()
	return problem


func is_unread(item: Dictionary) -> bool:
	var seen := str(app.get("config").call("get_value", "news", "seen"))
	if seen == "":  # never opened: only the newest is news, not every release there ever was
		var all := items()
		return not all.is_empty() and str(all[0]["id"]) == str(item["id"])
	return int(item["published"]) > int(seen)


func unread() -> int:
	return items().filter(is_unread).size()


## Everything there is now has been seen.
func mark_seen() -> void:
	var all := items()
	if all.is_empty() or unread() == 0:
		return
	app.get("config").call("set_value", "news", "seen", str(int(all[0]["published"])))
	changed.emit()
