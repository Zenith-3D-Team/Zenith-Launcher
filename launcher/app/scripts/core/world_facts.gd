extends RefCounted
## What Zenith notes of each world it plays (client world_facts.gd merged() has every name in it), for the Worlds page: `world-facts/<id>.json` in its user folder, `id` the
## checksum of the world's level-init.dat as eight hex digits (client save_files.gd world_mark). Only read here. Every field
## may be missing, a world that was never played in a Zenith that notes them has no file, and one written in a newer way isn't
## guessed at.
##
## Names come out of files that anybody can have made: read() gives them short and as plain text, for labels only.

const Paths := preload("res://scripts/core/paths.gd")

const FORMAT := 1
const FOLDER := "world-facts"
const MOST_BYTES := 512 * 1024
const MOST_MODS := 500
const NAMED := 40  # mods in the tooltip
const LONGEST := 60  # letters of a name
const FIRST_DAY := 1577836800  # the first of 2020: nothing was written before it
const AHEAD := 600  # seconds a clock that was set right may have been ahead
const TICKS := 60  # a second
const MOST_PACKS := 40
## Factorio itself, in its own list of mods.
const GAME := ["base", "core", "space-age", "quality", "elevated-rails", "recycler"]


static func file_of(id: String) -> String:
	return Paths.zenith_user_dir().path_join(FOLDER).path_join(id + ".json")


## [stamp, read(id)] when the file isn't as `stamp` says any more ("" at first), else []. On a worker.
static func if_changed(id: String, stamp: String) -> Array:
	var now := "none"
	if FileAccess.file_exists(file_of(id)):
		var at := int(FileAccess.get_modified_time(file_of(id)))
		now = "%d|%d" % [at, FileAccess.get_size(file_of(id))]
		if absi(int(Time.get_unix_time_from_system()) - at) < 2:
			now += "|new"  # it can be written again in the same second
	return [] if now == stamp else [now, read(id)]


## Whether it can be said when these facts were written.
static func dated(facts: Dictionary) -> bool:
	var at := int(facts.get("written", 0))
	return at >= FIRST_DAY and at <= int(Time.get_unix_time_from_system()) + AHEAD


## What is known of a world and can be shown; {} for none.
static func read(id: String) -> Dictionary:
	if RegEx.create_from_string("^[0-9a-f]{8}$").search(id) == null:
		return {}
	var f := FileAccess.open(file_of(id), FileAccess.READ) if FileAccess.file_exists(file_of(id)) else null
	if f == null or f.get_length() > MOST_BYTES:
		return {}
	var json := JSON.new()
	if json.parse(f.get_buffer(f.get_length()).get_string_from_utf8()) != OK or not json.data is Dictionary:
		return {}
	var d: Dictionary = json.data
	if _number(d, "format") != FORMAT or d.has("id") and str(d["id"]) != id:
		return {}
	var out := {}
	for key: String in ["ticks", "zenith_seconds", "platforms", "rockets", "written"]:
		if _number(d, key) >= 0:
			out[key] = _number(d, key)
	if plain(d.get("factorio")) != "":
		out["factorio"] = plain(d["factorio"])
	var names := _names(d.get("planets"))
	if not names.is_empty():
		out["planets"] = names
	if d.get("won") is bool and d["won"]:  # false says little: another scenario doesn't tell
		out["won"] = true
	if plain(d.get("current")) != "":
		out["current"] = _tidy(plain(d["current"]))
	var research: Variant = d.get("research")
	if research is Dictionary and _number(research, "done") >= 0 and _number(research, "total") >= maxi(1, _number(research, "done")):
		out["research"] = [_number(research, "done"), _number(research, "total")]
	var science: Variant = d.get("science")
	if science is Dictionary and science.get("all") is Array:
		var packs: Array = []  # [its own name, the one to show, whether something was researched with it]
		for one: Variant in (science["all"] as Array).slice(0, MOST_PACKS):
			if plain(one) != "":
				packs.append([one, _tidy(plain(one)), science.get("done") is Array and (science["done"] as Array).has(one)])
		if not packs.is_empty():
			out["science"] = packs
	if d.get("mods") is Array:
		var mods: Array = []
		var said: Array = (d["mods"] as Array).slice(0, MOST_MODS)
		if (d["mods"] as Array).size() >= MOST_MODS:  # Zenith writes no more than these
			out["mods_cut"] = (d["mods"] as Array).size()
		for m: Variant in said:
			if m is Dictionary and plain(m.get("name")) != "":
				if not GAME.has(m["name"]):
					mods.append([plain(m["name"]), plain(m.get("version"))])
				elif m["name"] == "space-age":
					out["space_age"] = true
		if said.is_empty() or not mods.is_empty() or said.any(func(m: Variant) -> bool: return m is Dictionary and GAME.has(m.get("name"))):
			out["mods"] = mods  # else none of it could be read
	return out


## The facts as [name, value, more: for a tooltip or ""], in the order they are shown.
static func lines(facts: Dictionary) -> Array:
	var out: Array = []
	if facts.has("factorio"):
		out.append(["Factorio", str(facts["factorio"]) + (", Space Age" if facts.has("space_age") else ""), ""])
	if facts.has("ticks"):
		out.append(["Time played", span(int(facts["ticks"]) / TICKS), "By the world's own clock, which goes on while the game is paused"])
	if int(facts.get("zenith_seconds", 0)) >= 60:
		out.append(["In Zenith", span(int(facts["zenith_seconds"])), ""])
	if facts.has("planets"):
		var names: Array = facts["planets"]
		out.append(["Planets" if names.size() > 1 else "Planet", ", ".join(PackedStringArray(names)), "Those you built on or have been to in Zenith"])
	if int(facts.get("platforms", 0)) > 0:
		out.append(["Space platforms", _count(int(facts["platforms"])), ""])
	if int(facts.get("rockets", 0)) > 0:
		out.append(["Rockets launched", _count(int(facts["rockets"])), ""])
	if facts.has("science"):
		var used := (facts["science"] as Array).filter(func(p: Array) -> bool: return p[2])
		out.append(["Science packs", "%d of %d" % [used.size(), (facts["science"] as Array).size()],
			"Something was researched with:\n" + "\n".join(PackedStringArray(used.map(func(p: Array) -> String: return p[1]))) if not used.is_empty() else ""])
	if facts.has("research"):
		out.append(["Research", "%s of %s" % [_count(facts["research"][0]), _count(facts["research"][1])],
			"Now: " + str(facts["current"]) if facts.has("current") else ""])
	elif facts.has("current"):
		out.append(["Research now", str(facts["current"]), ""])
	if facts.has("won"):
		out.append(["Game won", "Yes", ""])
	if facts.has("mods"):
		var mods: Array = facts["mods"]
		var many := _count(mods.size()) if not mods.is_empty() else "None"
		if facts.has("mods_cut"):
			many = "more than %d" % MOST_MODS if int(facts["mods_cut"]) > MOST_MODS else "%d or more" % mods.size()
		out.append(["Mods", many,
			"\n".join(PackedStringArray(mods.slice(0, NAMED).map(func(m: Array) -> String: return " ".join(PackedStringArray(m)).strip_edges())
				+ (["and %d more" % (mods.size() - NAMED) if not facts.has("mods_cut") else "and others"] if mods.size() > NAMED else [])))])
	return out


## "41 h 20 min", "12 min", "less than a minute".
static func span(seconds: int) -> String:
	if seconds < 60:
		return "less than a minute"
	var hours := seconds / 3600
	var minutes := seconds / 60 % 60
	if hours == 0:
		return "%d min" % minutes
	return "%s h" % _count(hours) + (" %d min" % minutes if hours < 100 and minutes > 0 else "")


## "12,345"
static func _count(n: int) -> String:
	var text := str(n)
	var at := text.length() - 3
	while at > 0:
		text = text.insert(at, ",")
		at -= 3
	return text


## A whole number that can be one, or -1.
static func _number(d: Dictionary, key: String) -> int:
	var v: Variant = d.get(key)
	return int(v) if (v is float or v is int) and float(v) >= 0.0 and float(v) < 1e15 and float(v) == floorf(float(v)) else -1


static func _names(all: Variant) -> Array:
	var out: Array = []
	for one: Variant in (all as Array).slice(0, 40) if all is Array else []:
		var name := plain(one)
		if name != "" and not out.has(_tidy(name)):
			out.append(_tidy(name))
	return out


## "Vulcanus" for "vulcanus".
static func _tidy(name: String) -> String:
	var words := name.replace("-", " ").replace("_", " ").strip_edges()
	return words.left(1).to_upper() + words.substr(1)


## One short line of what a file calls a name: no control characters, and none that turn the direction of the text around.
static func plain(said: Variant) -> String:
	if not said is String:
		return ""
	var out := ""
	var all := (said as String).left(LONGEST * 4)
	for i in all.length():
		var n := all.unicode_at(i)
		if n < 32 or n >= 0x7f and n < 0xa0 or n >= 0x200b and n < 0x2010 or n >= 0x2028 and n < 0x202f or n >= 0x2060 and n < 0x2070 or n == 0xfeff:
			continue
		out += all[i]
	out = out.strip_edges()
	return out if out.length() <= LONGEST else out.left(LONGEST - 1) + "…"
