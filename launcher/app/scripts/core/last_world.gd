extends RefCounted
## Which save the home page goes on with, and which other worlds stand under it. A world of Zenith's is one in its own folder, and
## one in Factorio's that was played or made in Zenith: Zenith 0.3.4 makes its worlds there and notes them in
## save-choices.json, only read here. That holds for whatever version is chosen now.
##
## What was played last decides, never a name: of the chosen world the save that anybody wrote or played last is taken, so
## that nobody goes on with an older copy while a newer state lies beside it.

const InPlace := preload("res://scripts/core/in_place.gd")
const Paths := preload("res://scripts/core/paths.gd")
const Saves := preload("res://scripts/core/saves.gd")


## The saves Zenith has notes of: {worlds: {the save as Saves._key() writes it: true}, last: the one played last, at: when it noted that}.
static func noted() -> Dictionary:
	var out := {"worlds": {}, "last": "", "at": 0}
	var worlds: Variant = InPlace._json(Paths.zenith_user_dir().path_join("save-choices.json")).get("worlds")
	for w: Variant in (worlds as Dictionary).values() if worlds is Dictionary else []:
		if w is Dictionary and w.get("path") is String and str(w["path"]) != "":
			out["worlds"][Saves._key(str(w["path"]))] = true
	var last := InPlace.last_in_zenith()
	if not last.is_empty():
		out["last"] = Saves._key(str(last["path"]))
		out["at"] = int(last["at"])
		out["worlds"][out["last"]] = true
	return out


## The saves with `zeniths` (the world was played or made in Zenith), `went_on` (when it was last played there, as far as it is
## known, 0 for never) and `state` (when what is in it came to be).
static func timed(all: Array, notes: Dictionary) -> Array:
	# Those in a folder the player added are for the Worlds page: a newer backup there mustn't be what Continue plays.
	return all.filter(func(s: Dictionary) -> bool: return str(s["source"]) != "custom").map(func(s: Dictionary) -> Dictionary:
		var t := s.duplicate()
		var key := Saves._key(str(s["path"]))
		var its: bool = notes["worlds"].has(key)
		t["zeniths"] = Saves.is_world(s) or its
		t["went_on"] = int(s["played"]) if str(s["source"]) == "zenith" else int(s["started"])
		if key == notes["last"]:
			t["went_on"] = maxi(int(t["went_on"]), int(notes["at"]))
		elif its and str(s["source"]) == "factorio":  # played before the last one; when, only its file says
			t["went_on"] = maxi(int(t["went_on"]), mini(int(s["modified"]), int(notes["at"]) - 1) if int(notes["at"]) > 0 else int(s["modified"]))
		t["state"] = int(t["went_on"]) if str(s["source"]) == "zenith" else maxi(int(t["went_on"]), int(s["modified"]))
		return t)


## [the save to go on with or {}, one of each other world], of timed() saves; `world` tells which are of one, else each is its own.
static func pick(saves: Array) -> Array:
	var worlds := {}
	for s: Dictionary in saves:
		var id := str(s.get("world", s["path"]))
		if not worlds.has(id):
			worlds[id] = []
		(worlds[id] as Array).append(s)
	var last := {}
	var at := -1
	var others: Array = []
	for all: Array in worlds.values():
		var its := all.filter(func(s: Dictionary) -> bool: return s["zeniths"])
		if its.is_empty():
			continue
		var best := _newest(its, "went_on")
		var when := int(best["went_on"])
		if InPlace.on:
			best = _newest([best] + all, "state")
		others.append(best)
		if when > at:
			at = when
			last = best
	others.erase(last)
	return [last, others]


static func _newest(saves: Array, by: String) -> Dictionary:
	var best: Dictionary = saves[0]
	for s: Dictionary in saves:
		if int(s[by]) > int(best[by]):
			best = s
	return best


## Whether playing this save plays a copy of it.
static func is_copied(save: Dictionary) -> bool:
	return (str(save["source"]) == "factorio" or bool(save.get("moved", false))) and not bool(save["in_place"])
