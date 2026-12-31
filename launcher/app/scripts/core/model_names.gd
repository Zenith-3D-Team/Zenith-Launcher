extends RefCounted
## What model files are called: which prototype's family a name belongs to, its variants and their labels. Zenith's own
## rules (client/scripts/world/model_packs.gd family() and variant_base(), model_packs_window.gd variant_label() and
## picker_variants()), whose tables tests/models_test.gd compares with these.
##
## `names` is every model name any pack has and `numbered` Factorio's prototypes ending in a number; a family depends on
## both. Filled once by model_catalogue.gd on a worker, then only read.

const ALWAYS_SUFFIXES := ["-entrance", "-output", "-input", "-sides", "-outer", "-inner", "-exit"]
const SUFFIXES := ["-straight-vertical-single", "-straight-horizontal", "-corner-down-right", "-straight-vertical",
	"-corner-down-left", "-corner-up-right", "-corner-up-left", "-gate-single-n", "-gate-single-e", "-gate-single-s", "-gate-single-w", "-ending-right", "-ending-down", "-ending-left",
	"-curve-right", "-curve-left", "-ending-up", "-t-right", "-t-down", "-t-left", "-gate-ns", "-gate-ew", "-gate-n", "-gate-e", "-gate-s", "-gate-w", "-sparse", "-attack", "-corpse",
	"-window", "-cross", "-pylon", "-start", "-south", "-t-up", "-east", "-west", "-rich", "-fill", "-wet", "-nesw", "-nes", "-nsw",
	"-esw", "-new", "-old", "-thin", "-end", "-ne", "-nw", "-ns", "-es", "-ew", "-sw", "-n", "-e", "-s", "-w", "-1", "-2", "-3"]
## An enemy up close, and its body there: kept with the enemy, which the game does by its own list (creature_models.gd).
const NEAR_SUFFIXES := ["-dead", "-near"]
const PREFIX_FAMILIES := {"cargo-bay-": "cargo-bay", "inserter-arm-basic-": "inserter", "inserter-arm-long-": "long-handed-inserter",
	"inserter-arm-bulk-": "bulk-inserter", "inserter-arm-stack-": "stack-inserter", "character-": "character",
	"demolisher-": "demolisher", "pump-wagon-arm-": "pump"}
const PART_FAMILIES := {"rocket-silo-rocket": "rocket-silo", "cargo-pod-container": "cargo-pod",
	"small-stomper-shell": "small-stomper-pentapod", "medium-stomper-shell": "medium-stomper-pentapod",
	"big-stomper-shell": "big-stomper-pentapod",
	"rail-ending": "straight-rail", "elevated-rail-ending": "elevated-straight-rail"}
const VARIANT_MAX := 99
const ORES := ["iron-ore", "copper-ore", "coal", "stone", "uranium-ore"]
const ORE_SUFFIXES := ["-rich", "-sparse", "-1"]
## A pipe's, heat pipe's or wall's sixteen shapes as four in the picker, by the file each kit has for its cross.
const CONNECTION_SHAPES := {
	"cross": [["straight-horizontal", "Straight"], ["corner-up-right", "Corner"], ["t-up", "T"], ["cross", "Cross"]],
	"nesw": [["ew", "Straight"], ["ne", "Corner"], ["new", "T"], ["nesw", "Cross"]],
}
## A tier drawn with another's model where a pack has no model of its own for it (model_library.gd TIER_TINTS,
## WHOLE_TINTS): prefix -> [the other's, the tier's colour].
const TIERS := {
	"fast-transport-belt": ["transport-belt", Color("d41001")], "express-transport-belt": ["transport-belt", Color("009ccf")],
	"turbo-transport-belt": ["transport-belt", Color("86b52c")], "fast-underground-belt": ["underground-belt", Color("a5342a")],
	"express-underground-belt": ["underground-belt", Color("58a4ca")], "turbo-underground-belt": ["underground-belt", Color("8ba847")],
	"fast-splitter": ["splitter", Color("e14c44")], "express-splitter": ["splitter", Color("5db4d7")],
	"turbo-splitter": ["splitter", Color("a7be52")], "fast-loader": ["loader", Color("d41001")],
	"express-loader": ["loader", Color("009ccf")], "turbo-loader": ["loader", Color("86b52c")],
	"linked-belt": ["underground-belt", Color("9ea3a6")], "infinity-pipe": ["pipe", Color(0.5, 0.5, 1.0)],
}
## Creatures drawn with another tier's model (creature_models.gd ALIASES).
const CREATURES := {
	"small-biter": "big-biter", "medium-biter": "big-biter", "behemoth-biter": "big-biter",
	"small-spitter": "big-spitter", "medium-spitter": "big-spitter", "behemoth-spitter": "big-spitter",
	"small-worm-turret": "big-worm-turret", "medium-worm-turret": "big-worm-turret", "behemoth-worm-turret": "big-worm-turret",
	"spitter-spawner": "biter-spawner", "small-wriggler-pentapod": "big-wriggler-pentapod",
	"medium-wriggler-pentapod": "big-wriggler-pentapod", "small-wriggler-pentapod-premature": "big-wriggler-pentapod",
	"medium-wriggler-pentapod-premature": "big-wriggler-pentapod", "big-wriggler-pentapod-premature": "big-wriggler-pentapod",
}

var names := {}
var numbered := {}
var _families := {}


func family(name: String) -> String:
	var key := name.to_lower()
	if not _families.has(key):
		_families[key] = _family(key)
	return _families[key]


func _family(f: String) -> String:
	for prefix: String in PREFIX_FAMILIES:
		if f.begins_with(prefix):
			return str(PREFIX_FAMILIES[prefix])
	if PART_FAMILIES.has(f):
		return str(PART_FAMILIES[f])
	var base := variant_base(f)
	if base != "":
		f = base
	var cut := _cut(f)
	while cut != "":
		f = cut
		cut = _cut(f)
	return f


## `f` without its last ending, "" when it has none to lose.
func _cut(f: String) -> String:
	for s: String in ALWAYS_SUFFIXES:
		if f.ends_with(s) and f.length() > s.length():
			return f.substr(0, f.length() - s.length())
	for s: String in SUFFIXES + NEAR_SUFFIXES:
		if f.ends_with(s) and names.has(f.substr(0, f.length() - s.length())):
			return f.substr(0, f.length() - s.length())
	return ""


## "rock-big" for "rock-big-3"; "" for a name that isn't a numbered variant ("assembling-machine-2" is its own).
func variant_base(name: String) -> String:
	var f := name.to_lower()
	var slash := f.rfind("/")  # an icon's "<kind>/<name>"
	var at := f.rfind("-")
	if at <= slash + 1 or not is_digits(f.substr(at + 1)) or numbered.has(f.substr(slash + 1)):
		return ""
	return f.substr(0, at)


## The variants of `name` in a pack's names: itself, then -1, -2... in order.
func variants_in(have: Dictionary, name: String) -> Array:
	var key := name.to_lower()
	var out: Array = [key] if have.has(key) else []
	if have.has(key + "-1"):
		for i in range(1, VARIANT_MAX + 1):
			var v := "%s-%d" % [key, i]
			if have.has(v) and not numbered.has(v.substr(v.rfind("/") + 1)):
				out.append(v)
	return out


## Names grouped with their numbered variants, sorted.
func grouped(have: Dictionary) -> Array:
	var out := {}
	for name: String in have:
		var base := variant_base(name)
		out[base if base != "" else name] = true
	var keys := out.keys()
	keys.sort()
	return keys


## Whether a pack's models draw `name`: it, its first numbered variant, or an ore's stages.
func provides(models: Dictionary, name: String) -> bool:
	if models.has(name) or (models.has(name + "-1") and not numbered.has(name + "-1")):
		return true
	return ORES.has(name) and ORE_SUFFIXES.any(func(s: String) -> bool: return models.has(name + s))


## [the model a tier is drawn with, its colour], [] for a name that is no tier's.
static func tier_base(name: String) -> Array:
	for prefix: String in TIERS:
		if name.begins_with(prefix):
			return [str(TIERS[prefix][0]) + name.substr(prefix.length()), TIERS[prefix][1]]
	return []


static func is_digits(s: String) -> bool:
	if s == "":
		return false
	for c in s:
		if c < "0" or c > "9":
			return false
	return true


## The variants of a family the picker offers.
static func picker_variants(fam: String, have: Array) -> Array:
	for cross: String in CONNECTION_SHAPES:
		if have.has(fam + "-" + cross):
			var out: Array = [fam] if have.has(fam) else []
			for shape: Array in CONNECTION_SHAPES[cross]:
				if have.has(fam + "-" + str(shape[0])):
					out.append(fam + "-" + str(shape[0]))
			return out
	if not fam.ends_with("transport-belt"):
		return have
	return have.filter(func(n: String) -> bool: return n != fam + "-start" and n != fam + "-end")


static func variant_label(fam: String, name: String) -> String:
	if name == fam:
		return "Main model"
	if name.begins_with("inserter-arm-"):
		return "Arm (%s)" % name.get_slice("-", name.get_slice_count("-") - 1)
	var rest := name.substr(fam.length() + 1) if name.begins_with(fam + "-") else name
	for cross: String in CONNECTION_SHAPES:
		if cross == "nesw" and not fam.ends_with("wall"):
			continue  # "ne" is a diagonal rail's too
		for shape: Array in CONNECTION_SHAPES[cross]:
			if rest == str(shape[0]):
				return str(shape[1])
	var known := {"wet": "Wet (fluid)", "start": "Start piece", "end": "End piece", "input": "Entrance", "entrance": "Entrance",
		"output": "Exit", "exit": "Exit"}
	if known.has(rest):
		return str(known[rest])
	var compass := {"n": "north", "e": "east", "s": "south", "w": "west"}
	return tidy(" ".join(Array(rest.split("-", false)).map(func(w: String) -> String: return str(compass.get(w, w)))))


## "Iron gear wheel" for "iron-gear-wheel".
static func tidy(name: String) -> String:
	var words := name.replace("-", " ")
	return words.substr(0, 1).to_upper() + words.substr(1)
