extends RefCounted
## How the model viewer draws: Zenith's own look at noon, as its Model packs window shows a machine that stands still.
## The light's numbers are in data/zenith_look.json (tools/zenith_models.gd writes them out of the game), the arithmetic in
## shaders/model.gdshader, and what a material's name and file mean here, copied from client/scripts/world/model_library.gd.
## Used on workers too: nothing here changes once the script is loaded.

const Names := preload("res://scripts/core/model_names.gd")
const MODEL := preload("res://shaders/model.gdshader")
const FLOOR := preload("res://shaders/floor.gdshader")
const NUMBERS := "res://data/zenith_look.json"

const BACKDROP := Color(0.15, 0.145, 0.14)
const LIGHTER := Color(0.44, 0.425, 0.41)  # behind a pack's small picture whose model is too dark for the other
const FLOOR_SHADOW := 0.6
const FILL_PITCH := 35.0  # looks.gd: the soft light from the camera's side
const FILL_YAW := 20.0
const FILL_SPECULAR := 0.25

const BELT := "belt_surface"
const BELT_SPEEDS := {"fast-": 3.75, "express-": 5.625, "turbo-": 7.5}
const BELT_SPEED := 1.875
const BELT_CHEVRONS := {"fast-": Color("e21400"), "express-": Color("00a4dd"), "turbo-": Color("91c42e")}
const BELT_CHEVRON := Color("edac04")
const BELT_CHEVRON_PERIODS := {"fast-": 1.0, "express-": 1.0, "turbo-": 2.0}
const BELT_CHEVRON_PERIOD := 0.5
## Turrets, which Zenith paints in the player's orange, and the picture of where, beside a model that has one.
const TURRETS := ["gun-turret", "laser-turret", "flamethrower-turret", "rocket-turret", "tesla-turret", "railgun-turret", "artillery-turret"]
const TURRET_MASK := "Gun_Turret_Mask.webp"
const TURRET_MATERIAL := "gun_turret"  # the one the picture is for
## How grimy a material is by a word of its name, the first that fits (CLASS_PARAMS); others are painted metal.
const GRIME := [["glass", 0.35], ["leaf", 0.25], ["flesh", 0.5], ["chitin", 0.5], ["_worm", 0.5], ["ice", 0.2], ["rubber", 0.4], [BELT, 0.4],
	["hazard_black", 0.4], ["soot", 0.4], ["steel_black", 0.4], ["bark", 0.7], ["wood", 0.7], ["stone", 0.6], ["concrete", 0.6], ["rust", 0.85]]
const GRIME_ELSE := 0.75
const TEXTURED_SHADE := 2.0
const GLOWING_SHADE := 0.3

static var light := _read()
static var _numbers := _light_numbers()
static var _shaders := _make_shaders()


static func _read() -> Dictionary:
	var said: Variant = JSON.parse_string(FileAccess.get_file_as_string(NUMBERS))
	return said["light"] if said is Dictionary and said.get("light") is Dictionary else {}


static func _three(name: String) -> Vector3:
	var a: Array = light.get(name, [0.0, 0.0, 0.0])
	return Vector3(a[0], a[1], a[2])


## What every model's material is told of the light.
static func _light_numbers() -> Dictionary:
	var sun := _three("sun")
	var most := maxf(sun[sun.max_axis_index()], 0.001)
	return {"sun": sun, "to_sun": _three("to_sun").normalized(), "sun_specular": light.get("sun_specular", 0.5), "sky": _three("sky"), "ground": _three("ground"),
		"exposure": light.get("exposure", 1.0), "fill": sun / most * float(light.get("fill", 0.0)), "fill_specular": FILL_SPECULAR,
		"to_fill": Basis.from_euler(Vector3(deg_to_rad(-FILL_PITCH), deg_to_rad(FILL_YAW), 0.0)).z}


## [solid, cut out, see-through], each [one-sided, two-sided]. Few, as the graphics card makes each ready the first time.
static func _make_shaders() -> Array:
	var out: Array = []
	for kind: String in ["", "CUT", "GLASS"]:
		var pair: Array = []
		for sides: String in ["cull_back", "cull_disabled"]:
			var s := Shader.new()
			s.code = MODEL.code.replace("render_mode cull_back,", "render_mode %s,%s" % [sides, " depth_prepass_alpha," if kind == "GLASS" else ""]) \
				.replace("//KIND", "#define " + kind if kind != "" else "")
			pair.append(s)
		out.append(pair)
	return out


## Linear, as the shaders want every colour.
static func linear(c: Color) -> Vector3:
	var l := c.srgb_to_linear()
	return Vector3(l.r, l.g, l.b)


static func to_sun() -> Vector3:
	return _numbers["to_sun"]


## A material of a file as Zenith draws it. `has`: {"picture": it has one for its colour, "glow_picture", "parts", "shaded"
## (TEXCOORD_4, and COLOR with TEXCOORD_1: what the corners of Zenith's own models carry)}. `pbr`: the pack asks to be drawn as its
## files say. `item`: items glow, while a machine that stands still doesn't.
static func material(m: BaseMaterial3D, file: String, pbr: bool, tint: Color, has: Dictionary, item := false) -> ShaderMaterial:
	var out := ShaderMaterial.new()
	var name := m.resource_name.to_lower()
	var pictured := bool(has.get("picture", false))
	var parts := bool(has.get("parts", false)) and not pictured
	var plain := (pbr or item) and not parts
	var model := file.get_file().get_basename().to_lower()
	out.resource_name = m.resource_name
	out.shader = _shaders[_kind(m, name, pictured)][1 if m.cull_mode == BaseMaterial3D.CULL_DISABLED else 0]
	var paint := linear(m.albedo_color)
	if tint != Color.WHITE and not item:
		if model.begins_with("pipe"):  # the infinity pipe is a pipe tinted all over
			paint *= linear(tint)
		elif name.contains("tier_paint") and not model.begins_with("transport-belt"):  # belts' frames are steel in every tier
			paint = linear(tint)
			parts = false
	var glows := m.emission_enabled
	var say := {"paint": Vector4(paint.x, paint.y, paint.z, m.albedo_color.a), "roughness": m.roughness, "metallic": m.metallic, "pictured": pictured, "pbr": plain,
		"parts": parts, "shaded": bool(has.get("shaded", false)), "cut_at": m.alpha_scissor_threshold if m.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR else 0.5,
		"normal_scale": m.normal_scale,
		"shade_strength": TEXTURED_SHADE if pictured else GLOWING_SHADE if glows else 1.0,
		"matt": plain and name.ends_with("_ore"), "grime": 0.0 if pictured or plain or glows or item else _grime(name)}
	if glows:
		say.merge({"glow": linear(m.emission) * m.emission_energy_multiplier, "lit": 1.0 if item else 0.0,
			"dims": not item and not bool(has.get("glow_picture", false)), "fades": not item})
	if item and not pbr:
		say.merge({"roughness": 0.8, "metallic": 0.0}, true)
	if TURRETS.has(model) and not item:
		say["turret"] = 1.0
	if name.contains(BELT):
		say.merge(belt(model, tint))
	say.merge(_numbers)
	for key: String in say:
		out.set_shader_parameter(key, say[key])
	return out


## Draws the insides of its faces too.
static func both_sides(m: ShaderMaterial) -> void:
	for pair: Array in _shaders:
		if m.shader == pair[0]:
			m.shader = pair[1]


## 0 solid, 1 cut out, 2 see-through.
static func _kind(m: BaseMaterial3D, name: String, pictured: bool) -> int:
	if m.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR or m.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_HASH:
		return 1
	if m.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
		return 0
	return 1 if pictured and name.contains(BELT) else 2  # Zenith cuts a see-through belt out


static func _grime(name: String) -> float:
	for g: Array in GRIME:
		if name.contains(g[0]):
			return g[1]
	return GRIME_ELSE


## What a belt's surface is told: its tier's arrows, and the way it runs. A tier without a model of its own is another's
## with a `tint`, which says which it is.
static func belt(model: String, tint: Color) -> Dictionary:
	var name := model
	if tint != Color.WHITE:
		for tier: String in Names.TIERS:
			if Names.TIERS[tier][1] == tint:
				name = tier
				break
	var out := {"belt": true, "belt_speed": BELT_SPEED, "chevron": linear(BELT_CHEVRON), "chevron_period": BELT_CHEVRON_PERIOD,
		"belt_way": -1.0 if model.ends_with("-output") else 1.0, "belt_shape": 1 if model.ends_with("-curve-left") else 2 if model.ends_with("-curve-right") else 0}
	for tier: String in BELT_SPEEDS:
		if name.begins_with(tier):
			out.merge({"belt_speed": BELT_SPEEDS[tier], "chevron": linear(BELT_CHEVRONS[tier]), "chevron_period": BELT_CHEVRON_PERIODS[tier]}, true)
	return out


static func floor_material() -> ShaderMaterial:
	var out := ShaderMaterial.new()
	out.shader = FLOOR
	out.set_shader_parameter("backdrop", linear(BACKDROP))
	out.set_shader_parameter("shadow", FLOOR_SHADOW)
	return out
