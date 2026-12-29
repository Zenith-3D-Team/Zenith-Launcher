extends RefCounted
## What makes a model whole: how it stands at rest, and which pieces of it the pack keeps in files of their own. Zenith's
## rules, from client/scripts/world/model_library.gd (lone_belt_pieces, lone_pipe_pieces), inserter_arms.gd
## (resting_pieces), model_rig.gd and the rig in client/native/belt_sim/src/inserter_arms_native.cpp.
## tests/whole_test.gd compares every model with the game's own; docs/ARCHITECTURE.md, "Every model whole".
##
## Only the rules: model_work.gd loads the pieces. On a worker.

const Names := preload("res://scripts/core/model_names.gd")

const LOOK := "res://data/zenith_look.json"
const LIT := "anim_lit_"  # shown by the game only while that lamp is lit
const BELT_KINDS := ["underground-belt", "lane-splitter", "splitter", "linked-belt"]
const PIPE_SHAPES := ["straight-vertical-single", "ending-up", "ending-right", "corner-up-right", "ending-down", "straight-vertical", "corner-down-right",
	"t-right", "ending-left", "corner-up-left", "straight-horizontal", "t-up", "corner-down-left", "t-left", "t-down", "cross"]
const PIPE_STUBS := {1: [Vector3(0, 0, -1), "ending-down"], 2: [Vector3(1, 0, 0), "ending-left"], 4: [Vector3(0, 0, 1), "ending-up"], 8: [Vector3(-1, 0, 0), "ending-right"]}
const PIPE_REACH := 0.45  # tiles: a side of a pipe this far out is open
const ARM_FAMILIES := {"long-handed-inserter": "long", "bulk-inserter": "bulk", "stack-inserter": "stack"}
const GRIP_HEIGHT := 0.22  # inserter_arms.gd HAND_HEIGHT - ITEM_DROP
const RIG_REACH := 0.98
const FACING_MARGIN := 0.03
const SAME_PLACE := 0.05  # tiles; and twice that in size: a moving part the model has already
enum { BASE, TABLE, LOWER, UPPER, PINCER_A, PINCER_B }

## Packs that made one the other way round: its barrels point west (turrets.gd head_front).
const FACING_WEST := ["builtin:fue5|gun-turret"]

static var _look: Dictionary = {}
static var _lock := Mutex.new()


# --- the pieces -------------------------------------------------------------------------------------------------------

## The pieces model `name` is shown with, of those the pack `have`s: [{"model", "at": its place, "tint", "side": only when
## the model is open there, a bit of PIPE_STUBS}]. `key`: whose version it is, a tier perhaps drawn with another's model.
static func pieces(have: Dictionary, name: String, key: String) -> Array:
	var out := _belt_pieces(have, name, key)
	if out.is_empty():
		out = _pipe_pieces(have, name)
	return _arm_pieces(have, name) if out.is_empty() else out


static func _belt_pieces(have: Dictionary, name: String, key: String) -> Array:
	var ends := ["-start", "-end"]
	var at := [0.0]
	var turned := false
	var belt := name
	if name.ends_with("-input") or name.ends_with("-output"):
		turned = name.ends_with("-output")  # its model is turned round, the belt in it goes on ahead
		ends = ["-end"] if turned else ["-start"]
		belt = name.trim_suffix("-output" if turned else "-input")
		if not belt.ends_with("underground-belt") and not belt.ends_with("linked-belt"):
			return []
	elif name.ends_with("splitter"):
		at = [0.0] if name.ends_with("lane-splitter") else [-0.5, 0.5]
	elif not name.ends_with("transport-belt"):
		return []
	var tier := belt if belt.length() > key.length() else key
	for kind: String in BELT_KINDS:
		if tier.contains(kind):
			tier = tier.replace(kind, "transport-belt")
			break
	if not tier.ends_with("transport-belt"):
		tier = "transport-belt"
	var tint: Array = Names.tier_base(tier)
	var facing := Basis(Vector3.UP, -PI / 2.0 if turned else PI / 2.0)
	var out: Array = []
	for x: float in at:
		for end: String in ends:
			if not have.has("transport-belt" + end):
				continue
			var own := have.has(tier + end)
			out.append({"model": (tier if own else "transport-belt") + end, "at": Transform3D(facing, Vector3(x, 0, 0)),
				"tint": Color.WHITE if own or tint.is_empty() else tint[1], "side": 0})
	return out


static func _pipe_pieces(have: Dictionary, name: String) -> Array:
	var proto := name
	var sides := -1
	for i in PIPE_SHAPES.size():
		if name.ends_with("-" + PIPE_SHAPES[i]):
			proto = name.trim_suffix("-" + PIPE_SHAPES[i])
			sides = i
			break
	var out: Array = []
	if not have.has(proto + "-ending-up"):
		return out
	for bit: int in PIPE_STUBS:
		if sides & bit != 0 and have.has(proto + "-" + str(PIPE_STUBS[bit][1])):
			out.append({"model": proto + "-" + str(PIPE_STUBS[bit][1]), "at": Transform3D(Basis.IDENTITY, PIPE_STUBS[bit][0]), "tint": null,
				"side": bit if sides < 0 else 0})
	return out


## The sides a pipe with this box is open at, bits of PIPE_STUBS.
static func open_sides(box: AABB) -> int:
	return (1 if box.position.z <= -PIPE_REACH else 0) | (2 if box.end.x >= PIPE_REACH else 0) \
		| (4 if box.end.z >= PIPE_REACH else 0) | (8 if box.position.x <= -PIPE_REACH else 0)


## Where the game holds an idle arm comes out of the game itself (tools/zenith_models.gd): the pieces and their places.
static func _arm_pieces(have: Dictionary, name: String) -> Array:
	var out: Array = []
	for p: Array in look("arms").get(name, []):
		if not have.has(p[0]):
			return []
		var n: Array = p[1]
		var at := Transform3D(Vector3(n[0], n[1], n[2]), Vector3(n[3], n[4], n[5]), Vector3(n[6], n[7], n[8]), Vector3(n[9], n[10], n[11]))
		out.append({"model": str(p[0]), "at": at, "tint": Color(str(p[2])), "side": 0})
	return out


## What the game says of its own arms and turrets, kept in data/ ("arms", "turrets").
static func look(part: String) -> Dictionary:
	_lock.lock()
	if _look.is_empty():
		var said: Variant = JSON.parse_string(FileAccess.get_file_as_string(LOOK))
		_look = said if said is Dictionary else {"arms": {}}
	_lock.unlock()
	return _look.get(part, {})


## Hides the moving parts of `piece`, at `at`, that `host` has already: a splitter's own rollers, turning out of step.
static func hide_doubled(host: Node, piece: Node, at: Transform3D) -> void:
	var there := _moving_boxes(host, Transform3D.IDENTITY)
	for p: Array in _moving_boxes(piece, at):
		var box: AABB = p[1]
		for other: Array in there:
			var theirs: AABB = other[1]
			if box.get_center().distance_to(theirs.get_center()) < SAME_PLACE and box.size.distance_to(theirs.size) < SAME_PLACE * 2.0:
				(p[0] as Node3D).visible = false


## [[a mesh its clips move by itself, its box], ...]
static func _moving_boxes(root: Node, at: Transform3D) -> Array:
	var out: Array = []
	for player: AnimationPlayer in players(root):
		for clip in clips_together(player):
			var anim := player.get_animation(clip)
			for t in anim.get_track_count():
				var mi := player.get_node(player.root_node).get_node_or_null(NodePath(anim.track_get_path(t).get_concatenated_names())) as MeshInstance3D
				if mi != null and mi.mesh != null and not out.any(func(o: Array) -> bool: return o[0] == mi):
					out.append([mi, at * _place(root, mi) * mi.mesh.get_aabb()])
	return out


static func _place(root: Node, node: Node) -> Transform3D:
	var at := Transform3D.IDENTITY
	while node != null:
		if node is Node3D:
			at = (node as Node3D).transform * at
		if node == root:
			break
		node = node.get_parent()
	return at


# --- at rest ----------------------------------------------------------------------------------------------------------

static func players(node: Node) -> Array:
	var out: Array = [node] if node is AnimationPlayer else []
	for c in node.get_children():
		out.append_array(players(c))
	return out


## Its clips that play at the same time: Blender writes one for each thing that moves. Of two that move the same thing (a
## walk and a run) the first.
static func clips_together(player: AnimationPlayer) -> PackedStringArray:
	var out := PackedStringArray()
	var taken := {}
	for name in player.get_animation_list():
		var clip := player.get_animation(name)
		var moves: Array = range(clip.get_track_count()).map(func(t: int) -> String: return "%s %d" % [clip.track_get_path(t), clip.track_get_type(t)])
		if moves.any(func(m: String) -> bool: return taken.has(m)):
			continue
		out.append(name)
		for m: String in moves:
			taken[m] = true
	return out


## Puts it as the game shows it standing still: at the first moment of its clips, its lamps out.
static func rest(root: Node) -> void:
	for player: AnimationPlayer in players(root):
		var from := player.get_node_or_null(player.root_node)
		if from == null:
			continue
		for name in clips_together(player):
			_pose(from, player.get_animation(name))
	_put_out(root)


static func _pose(from: Node, clip: Animation) -> void:
	for t in clip.get_track_count():
		var path := clip.track_get_path(t)
		var node := from.get_node_or_null(NodePath(path.get_concatenated_names())) as Node3D
		if node == null or clip.track_get_key_count(t) == 0:
			continue
		var skeleton := node as Skeleton3D if path.get_subname_count() > 0 else null
		var bone := skeleton.find_bone(path.get_concatenated_subnames()) if skeleton != null else -1
		if path.get_subname_count() > 0 and bone < 0:
			continue
		match clip.track_get_type(t):
			Animation.TYPE_POSITION_3D:
				var p := clip.position_track_interpolate(t, 0.0)
				if bone >= 0:
					skeleton.set_bone_pose_position(bone, p)
				else:
					node.position = p
			Animation.TYPE_ROTATION_3D:
				var q := clip.rotation_track_interpolate(t, 0.0)
				if bone >= 0:
					skeleton.set_bone_pose_rotation(bone, q)
				else:
					node.quaternion = q
			Animation.TYPE_SCALE_3D:
				var s := clip.scale_track_interpolate(t, 0.0)
				if bone >= 0:
					skeleton.set_bone_pose_scale(bone, s)
				else:
					node.scale = s


## A turret's head as it waits, folded (client/native/belt_sim/src/anim_native.cpp compute_turret_pose).
static func fold(root: Node, name: String, pack: String) -> bool:
	var pose: Dictionary = look("turrets").get(name, {})
	if pose.is_empty():
		return false
	var head: Node3D = null
	for n in root.find_children("anim_turret_head*", "Node3D", true, false):
		head = n
		break
	if head == null:
		return false
	var box := AABB()
	for mi: MeshInstance3D in head.find_children("*", "MeshInstance3D", true, false) + ([head] if head is MeshInstance3D else []):
		if mi.mesh != null:
			var one := _place(root, mi) * mi.mesh.get_aabb()
			box = one if not box.has_volume() else box.merge(one)
	var turn := Basis(Vector3.RIGHT, float(pose.get("pitch", 0.0))) * Basis.from_scale(Vector3(float(pose.get("squeeze", 1.0)), 1, 1))
	var by := turn * Vector3(0, float(pose.get("drop", 0.0)) * box.size.y, float(pose.get("back", 0.0)) * box.size.z)
	if FACING_WEST.has(pack + "|" + name):
		turn *= Basis(Vector3.UP, -PI / 2.0)
	head.transform = head.transform * Transform3D(turn, by)
	return true


static func _put_out(node: Node) -> void:
	if node is Node3D and str(node.name).to_lower().begins_with(LIT):
		(node as Node3D).visible = false
	for c in node.get_children():
		_put_out(c)


## Where each bone of a mesh's skin takes a corner of it, by the skin's own numbering; empty without one.
static func bones_of(mi: MeshInstance3D) -> Array:
	var skeleton := mi.get_node_or_null(mi.skeleton) as Skeleton3D
	if skeleton == null or mi.skin == null:
		return []
	return range(mi.skin.get_bind_count()).map(func(i: int) -> Transform3D:
		return skeleton.get_bone_global_pose(_bone(skeleton, mi.skin, i)) * mi.skin.get_bind_pose(i))


static func _bone(skeleton: Skeleton3D, skin: Skin, bind: int) -> int:
	return skeleton.find_bone(skin.get_bind_name(bind)) if skin.get_bind_name(bind) != "" else skin.get_bind_bone(bind)


# --- an inserter with bones -------------------------------------------------------------------------------------------

## Reaches an inserter's arm out over its pickup, as an idle one's in the game, and turns it to face north. False when it
## isn't one mesh with an arm in it. `arrays`: a mesh -> its surfaces' arrays.
static func reach(root: Node3D, name: String, arrays: Dictionary) -> bool:
	if not name.ends_with("inserter"):
		return false
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var skeleton := mi.get_node_or_null(mi.skeleton) as Skeleton3D
		if skeleton == null or mi.skin == null or not arrays.has(mi.mesh):
			continue
		var roles := _roles(skeleton, mi.skin)
		if roles.is_empty():
			continue
		var at := _place(root, mi)
		var rig := _rig(arrays[mi.mesh], at, mi.skin, skeleton, roles)
		if rig.is_empty():
			continue
		_reach(root, mi, skeleton, at, rig, roles, 2.0 if ARM_FAMILIES.get(name) == "long" else 1.0)
		return true
	return false


## Which part of the arm each joint of the skin belongs to; empty when it has none (model_rig.gd roles).
static func _roles(skeleton: Skeleton3D, skin: Skin) -> PackedInt32Array:
	var own := {}  # bone -> its part
	var pincers: Array = []
	var lower := -1
	for i in skin.get_bind_count():
		var bone := _bone(skeleton, skin, i)
		if bone < 0:
			return PackedInt32Array()
		var plain := skeleton.get_bone_name(bone).to_lower()
		for c in [" ", "_", "-", "."]:
			plain = plain.replace(c, "")
		if plain == "lowerarm":
			own[bone] = LOWER
			lower = bone
		elif plain == "upperarm":
			own[bone] = UPPER
		elif plain.begins_with("pincer"):
			pincers.append([plain, bone])
	if own.size() < 2 or pincers.is_empty():
		return PackedInt32Array()
	pincers.sort_custom(func(a: Array, b: Array) -> bool: return str(a[0]) < str(b[0]))
	for i in mini(pincers.size(), 2):
		own[pincers[i][1]] = PINCER_A + i
	var table := skeleton.get_bone_parent(lower)
	if table >= 0 and skeleton.get_bone_parent(table) >= 0 and not own.has(table):
		own[table] = TABLE
	var out := PackedInt32Array()
	for i in skin.get_bind_count():
		var bone := _bone(skeleton, skin, i)
		while bone >= 0 and not own.has(bone):
			bone = skeleton.get_bone_parent(bone)
		out.append(int(own.get(bone, BASE)))
	return out


## The arm's measures in the model's space, turned to face north (model_rig.gd build): {turn, heads, elbow, grip, hinge}.
static func _rig(surfaces: Array, at: Transform3D, skin: Skin, skeleton: Skeleton3D, roles: PackedInt32Array) -> Dictionary:
	var heads: Array = [null, null, null, null, null, null]
	for i in roles.size():
		var up := skeleton.get_bone_parent(_bone(skeleton, skin, i))
		var first := true
		for k in roles.size():
			if _bone(skeleton, skin, k) == up and roles[k] == roles[i]:
				first = false
		if first and roles[i] != BASE:
			heads[roles[i]] = at * skin.get_bind_pose(i).affine_inverse().origin
	if heads[LOWER] == null or heads[UPPER] == null:
		return {}
	var corners := _by_part(surfaces, at, roles)
	var turn := _facing(corners[BASE])
	var yaw := Basis(Vector3.UP, turn)
	for p in heads.size():
		if heads[p] != null and not (corners[p] as PackedVector3Array).is_empty():
			heads[p] = yaw * (heads[p] as Vector3)
			corners[p] = Transform3D(yaw, Vector3.ZERO) * (corners[p] as PackedVector3Array)
		elif p != LOWER and p != UPPER:
			heads[p] = null
		else:
			heads[p] = yaw * (heads[p] as Vector3)
	var pincers: Array = [PINCER_A, PINCER_B].filter(func(p: int) -> bool: return heads[p] != null)
	if pincers.is_empty():
		return {}
	var wrist := Vector3.ZERO
	for p: int in pincers:
		wrist += (heads[p] as Vector3) / pincers.size()
	var along := (wrist - (heads[UPPER] as Vector3)).normalized()
	if along.length() < 0.5:
		return {}
	var sides: Array = []
	var reaches := 0.0
	for p: int in pincers:
		var middle := Vector3.ZERO
		for v: Vector3 in corners[p]:
			middle += v
			reaches = maxf(reaches, (v - wrist).dot(along))
		middle = middle / (corners[p] as PackedVector3Array).size() - wrist
		sides.append(middle - along * middle.dot(along))
	var hinge: Vector3 = (sides[1] as Vector3) - (sides[0] as Vector3) if sides.size() > 1 else sides[0]
	hinge -= along * hinge.dot(along)
	if hinge.length() < 0.001:
		hinge = yaw * Vector3.BACK
	return {"turn": turn, "heads": heads, "hinge": hinge.normalized(), "grip": wrist + along * (reaches * 0.5)}


## The corners each part moves, in the model's space: those its bones pull at most.
static func _by_part(surfaces: Array, at: Transform3D, roles: PackedInt32Array) -> Array:
	var lists: Array = [[], [], [], [], [], []]
	for arrays: Array in surfaces:
		if arrays[Mesh.ARRAY_BONES] == null or arrays[Mesh.ARRAY_WEIGHTS] == null:
			continue
		var corners: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var per := bones.size() / maxi(corners.size(), 1)
		for v in corners.size():
			var best := v * per
			for k in range(v * per + 1, v * per + per):
				if weights[k] > weights[best]:
					best = k
			(lists[roles[bones[best]] if bones[best] < roles.size() else BASE] as Array).append(corners[v])
	return lists.map(func(l: Array) -> PackedVector3Array: return at * PackedVector3Array(l))


## The turn that puts the leg reaching furthest at the back, to the north (model_rig.gd facing).
static func _facing(points: PackedVector3Array) -> float:
	var ways := [Vector3.FORWARD, Vector3.RIGHT, Vector3.BACK, Vector3.LEFT]
	var far := [-INF, -INF, -INF, -INF]
	for v in points:
		for k in 4:
			far[k] = maxf(far[k], v.dot(ways[k]))
	var best := far.find(far.max())
	var next := far.duplicate()
	next.remove_at(best)
	return 0.0 if best == 0 or points.is_empty() or float(far[best]) - float(next.max()) < FACING_MARGIN else [0.0, PI / 2.0, PI, -PI / 2.0][best]


## The pose (inserter_arms_native.cpp rig_arms_impl) with an open hand over the pickup, `far` tiles north. The skin takes
## it, not the bones: an arm too short for its reach is stretched along itself, which a bone's own turn and size can't say.
static func _reach(root: Node3D, mi: MeshInstance3D, skeleton: Skeleton3D, at: Transform3D, rig: Dictionary, roles: PackedInt32Array, far: float) -> void:
	var heads: Array = rig["heads"]
	var hinge: Vector3 = rig["hinge"]
	var elbow_rest: Vector3 = heads[UPPER]
	var grip_rest: Vector3 = rig["grip"]
	var shoulder_rest: Vector3 = heads[LOWER]
	var out := Vector3.FORWARD
	var across := Vector3.RIGHT
	var table := _aim(Vector3.UP, hinge, Vector3.UP, across)
	var pivot: Vector3 = heads[TABLE] if heads[TABLE] != null else shoulder_rest
	var shoulder := pivot + table * (shoulder_rest - pivot)
	var grip := Vector3(0, GRIP_HEIGHT, 0) + out * far
	var upper := shoulder_rest.distance_to(elbow_rest)
	var fore := elbow_rest.distance_to(grip_rest)
	var stretch := maxf(shoulder.distance_to(grip) / ((upper + fore) * RIG_REACH), 1.0)
	var elbow := _elbow(shoulder, grip, out, upper * stretch, fore * stretch)
	var lower_turn := _aim(elbow_rest - shoulder_rest, hinge, elbow - shoulder, across) * _along(elbow_rest - shoulder_rest, stretch)
	var upper_turn := _aim(grip_rest - elbow_rest, hinge, grip - elbow, across) * _along(grip_rest - elbow_rest, stretch)
	var turned := Transform3D(Basis(Vector3.UP, rig["turn"]), Vector3.ZERO)
	var from := [Vector3.ZERO, pivot, shoulder_rest, elbow_rest, elbow_rest, elbow_rest]
	var to := [Vector3.ZERO, pivot, shoulder, elbow, elbow, elbow]
	var turns := [Basis.IDENTITY, table, lower_turn, upper_turn, upper_turn, upper_turn]
	for i in roles.size():
		var r := roles[i]
		var move := Transform3D(turns[r], to[r]) * Transform3D(Basis.IDENTITY, -(from[r] as Vector3))
		var wanted := (turned * at).affine_inverse() * move * turned * at
		mi.skin.set_bind_pose(i, skeleton.get_bone_global_pose(_bone(skeleton, mi.skin, i)).affine_inverse() * wanted)
	root.transform = turned * root.transform


static func _elbow(shoulder: Vector3, wrist: Vector3, out: Vector3, upper: float, fore: float) -> Vector3:
	var way := wrist - shoulder
	var d := clampf(way.length(), 0.05, upper + fore - 0.001)
	var lift := atan2(way.y, way.x * out.x + way.z * out.z) + acos(clampf((upper * upper + d * d - fore * fore) / (2.0 * upper * d), -1.0, 1.0))
	return shoulder + out * cos(lift) * upper + Vector3.UP * sin(lift) * upper


static func _frame(way: Vector3, hinge: Vector3) -> Basis:
	var y := way.normalized()
	var z := (hinge - y * hinge.dot(y)).normalized()
	return Basis(y.cross(z), y, z)


static func _aim(rest_way: Vector3, rest_hinge: Vector3, way: Vector3, hinge: Vector3) -> Basis:
	return _frame(way, hinge) * _frame(rest_way, rest_hinge).inverse()


static func _along(way: Vector3, stretch: float) -> Basis:
	var d := way.normalized()
	return Basis(Vector3.RIGHT + d * d.x * (stretch - 1.0), Vector3.UP + d * d.y * (stretch - 1.0), Vector3.BACK + d * d.z * (stretch - 1.0))
