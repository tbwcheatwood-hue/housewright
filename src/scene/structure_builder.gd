extends RefCounted
class_name HWStructureBuilder
## Builds the whole house from the project dictionary. No geometry is stored in the project.
## Every GeometryInstance3D in the result is tagged with hw_layer / hw_roof / hw_kind / hw_id /
## hw_pickable so the scene view can clip, ghost, isolate, fade and pick it.
##
## The node tree is split into independent subtrees per level and subsystem:
##   HouseRoot/foundation
##   HouseRoot/level_<id>/walls | openings | floors | framing | stairs | roof | deck | services | furnishings
## `update(project, opts)` compares deterministic fingerprints of each subtree's inputs and only
## rebuilds the subtrees that changed (dirty-flag incremental rebuild). Untouched roofs,
## foundations, decks, framing and furnishings are reused as-is.
##
## Repeated non-pickable overlays (studs, plates, joists, rafters, seams, rails, risers, stringers)
## are MultiMeshInstance3D batches (see build_batch.gd); lumber and concrete pieces are described
## by deterministic `members` metadata (see member_log.gd) for the Phase 2 takeoff.

const Schema = preload("res://src/core/schema.gd")
const Geometry = preload("res://src/core/geometry.gd")
const Kit = preload("res://src/art/mesh_kit.gd")
const Furniture = preload("res://src/art/furniture.gd")
const Collision = preload("res://src/walkthrough/collision.gd")
const Batch = preload("res://src/scene/builders/build_batch.gd")
const FoundationBuilder = preload("res://src/scene/builders/foundation_builder.gd")
const DeckBuilder = preload("res://src/scene/builders/deck_builder.gd")
const FramingBuilder = preload("res://src/scene/builders/framing_builder.gd")
const RoofBuilder = preload("res://src/scene/builders/roof_builder.gd")
const StairBuilder = preload("res://src/scene/builders/stair_builder.gd")
const MEPBuilder = preload("res://src/scene/builders/mep_builder.gd")

const LYR_FOUNDATION := "foundation"
const LYR_FRAMING := "framing"
const LYR_ENVELOPE := "envelope"
const LYR_FINISHES := "finishes"
const LYR_FURNISHINGS := "furnishings"
const LEVEL_KINDS := ["walls", "openings", "floors", "framing", "stairs", "roof", "deck", "services", "furnishings"]

var _parent: Node3D = null
var _root: Node3D = null
var _project: Dictionary = {}
var _opts: Dictionary = {}
var _subtrees: Dictionary = {}
var _last_result: Dictionary = {}

# ---------------------------------------------------------------------------
# Public session API
# ---------------------------------------------------------------------------

static func begin(parent: Node3D, project: Dictionary, opts: Dictionary = {}) -> HWStructureBuilder:
	## Clears the parent, builds the whole house once and returns a session for incremental updates.
	var session: HWStructureBuilder = HWStructureBuilder.new()
	session._start(parent, project, opts)
	return session

static func full_build(parent: Node3D, project: Dictionary, opts: Dictionary = {}) -> Dictionary:
	## Stateless full build. Shape: {root, pickables, all_meshes, bounds, missing_parts, members,
	## stats, rebuilt}.
	var session: HWStructureBuilder = begin(parent, project, opts)
	return session.last_result()

static func subsystem_fingerprint(project: Dictionary, key: String, opts: Dictionary = {}) -> String:
	## Deterministic fingerprint of the inputs a subtree depends on (see _fingerprint_for).
	return _fingerprint_for(key, project, opts)

func last_result() -> Dictionary:
	return _last_result

func dispose() -> void:
	## Frees the house root and clears the session state.
	for key_v in _subtrees.keys():
		_free_extra(_subtrees[key_v])
	_subtrees.clear()
	if is_instance_valid(_root):
		var p: Node = _root.get_parent()
		if p != null:
			p.remove_child(_root)
		_root.free()
	_root = null
	_last_result = {}

func _start(parent: Node3D, project: Dictionary, opts: Dictionary = {}) -> void:
	_parent = parent
	for c in parent.get_children():
		parent.remove_child(c)
		c.free()
	_root = Node3D.new()
	_root.name = "HouseRoot"
	parent.add_child(_root)
	_subtrees = {}
	update(project, opts)

func update(project: Dictionary, opts: Dictionary = {}) -> Dictionary:
	## Rebuilds only the subtrees whose inputs changed. Returns the same shape as full_build plus
	## `rebuilt`: the keys that were rebuilt in this call (empty when nothing changed).
	_project = project.duplicate(true)
	_opts = opts.duplicate(true)
	if not is_instance_valid(_root):
		return {}
	var keys: Array = _subsystem_keys(_project)
	var rebuilt: Array = []
	# Free subtrees whose level no longer exists.
	for key_v in _subtrees.keys():
		if not keys.has(key_v):
			var stale: Dictionary = _subtrees[key_v]
			_free_extra(stale)
			var sn: Variant = stale.get("node", null)
			if sn is Node3D and is_instance_valid(sn):
				(sn as Node3D).free()
			_subtrees.erase(key_v)
	# Drop empty level containers left behind by removed levels.
	for c in _root.get_children():
		if str(c.name).begins_with("level_") and c.get_child_count() == 0:
			_root.remove_child(c)
			c.free()
	for key_v in keys:
		var key: String = str(key_v)
		var fp: String = _fingerprint_for(key, _project, _opts)
		var st: Dictionary = _subtrees.get(key, {})
		if st.is_empty():
			var container: Node3D = _ensure_container(key)
			st = {"node": container, "fp": "", "members": [], "missing": [], "extra": [], "built": false}
			_subtrees[key] = st
		if bool(st.get("built", false)) and str(st.get("fp", "")) == fp:
			continue
		_free_extra(st)
		var node: Node3D = st["node"]
		_clear_children(node)
		var res: Dictionary = _run_subsystem(key)
		st["members"] = res.get("members", [])
		st["missing"] = res.get("missing", [])
		st["extra"] = res.get("extra", [])
		st["fp"] = fp
		st["built"] = true
		rebuilt.append(key)
	_last_result = _assemble(rebuilt)
	return _last_result

# ---------------------------------------------------------------------------
# Node tree helpers and result assembly
# ---------------------------------------------------------------------------

static func _safe_name(id: String) -> String:
	return id.replace("/", "_").replace(" ", "_")

func _child_named(parent: Node, node_name: String) -> Node3D:
	var existing: Node = parent.get_node_or_null(node_name)
	if existing is Node3D:
		return existing as Node3D
	var c := Node3D.new()
	c.name = node_name
	parent.add_child(c)
	return c

func _ensure_container(key: String) -> Node3D:
	var kind := str(key.get_slice(":", 0))
	if not key.contains(":"):
		return _child_named(_root, kind)
	var lid := str(key.get_slice(":", 1))
	var lvl: Node3D = _child_named(_root, "level_" + _safe_name(lid))
	return _child_named(lvl, kind)

func _clear_children(node: Node3D) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.free()

func _free_extra(st: Dictionary) -> void:
	for n in st.get("extra", []):
		if n is Node and is_instance_valid(n):
			(n as Node).free()
	st["extra"] = []

func _run_subsystem(key: String) -> Dictionary:
	var kind := str(key.get_slice(":", 0))
	var lid := str(key.get_slice(":", 1)) if key.contains(":") else ""
	var node: Node3D = _subtrees[key]["node"]
	var level: Dictionary = Schema.level_by_id(_project, lid) if lid != "" else {}
	match kind:
		"walls":
			return _build_walls(node, _project, lid, level)
		"openings":
			return _build_openings(node, _project, lid, level)
		"floors":
			return _build_floors(node, _project, lid, level)
		"framing":
			return FramingBuilder.build(node, _project, lid, level, _opts)
		"stairs":
			return StairBuilder.build(node, _project, lid, level, _opts)
		"roof":
			return RoofBuilder.build(node, _project, lid, level, _opts)
		"deck":
			return DeckBuilder.build(node, _project, lid, level, _opts)
		"services":
			return MEPBuilder.build(node, _project, lid, level, _opts)
		"furnishings":
			return _build_furniture(node, _project, lid, level)
		"foundation":
			return FoundationBuilder.build(node, _project, _opts)
	return {"members": [], "missing": [], "extra": []}

static func _collect(node: Node, pickables: Array, all_meshes: Array) -> void:
	for c in node.get_children():
		if c is GeometryInstance3D and c.has_meta("hw_layer"):
			all_meshes.append(c)
			if bool(c.get_meta("hw_pickable", false)):
				pickables.append(c)
		_collect(c, pickables, all_meshes)

func _assemble(rebuilt: Array) -> Dictionary:
	var pickables: Array = []
	var all_meshes: Array = []
	_collect(_root, pickables, all_meshes)
	var missing: Array = []
	# Reported once when the project has no supported roof definition at all.
	if RoofBuilder.first_gable_roof(_project).is_empty():
		missing.append("Roof: no roof is defined for this layout.")
	var keys: Array = _subtrees.keys()
	keys.sort()
	var members: Array = []
	for key_v in keys:
		var st: Dictionary = _subtrees[key_v]
		missing.append_array(st.get("missing", []))
		members.append_array(st.get("members", []))
	var ext: Rect2 = Geometry.exterior_bounds(_project)
	# Legacy (v1) camera box merged with the real geometry box, so basements, upper storeys
	# and stairs are always inside the bounds while the demo keeps its familiar box.
	var bounds := AABB(
		Vector3(ext.position.x - 1.0, -0.4, ext.position.y - 1.0),
		Vector3(ext.size.x + 2.0, 5.6, ext.size.y + 4.8))
	var content: AABB = _content_aabb(_root)
	if content.size.length_squared() > 0.0:
		bounds = bounds.merge(content)
	var mesh_instances: int = 0
	var batch_count: int = 0
	var batch_instances: int = 0
	for m in all_meshes:
		if m is MultiMeshInstance3D:
			batch_count += 1
			var mm: MultiMesh = (m as MultiMeshInstance3D).multimesh
			if mm != null:
				batch_instances += mm.instance_count
		else:
			mesh_instances += 1
	var stats: Dictionary = {
		"meshes": all_meshes.size(),
		"mesh_instances": mesh_instances,
		"multimesh_batches": batch_count,
		"multimesh_instances": batch_instances,
		"pickables": pickables.size(),
		"members": members.size(),
		"subsystems": _subtrees.size(),
	}
	return {
		"root": _root,
		"pickables": pickables,
		"all_meshes": all_meshes,
		"bounds": bounds,
		"missing_parts": missing,
		"members": members,
		"stats": stats,
		"rebuilt": rebuilt.duplicate(),
	}

# ---------------------------------------------------------------------------
# Subsystem keys and dirty-flag fingerprints
# ---------------------------------------------------------------------------

static func _subsystem_keys(project: Dictionary) -> Array:
	var keys: Array = ["foundation"]
	var lids: Array = []
	for l in project.get("levels", []):
		if l is Dictionary:
			var lid := str(l.get("id", ""))
			if lid != "" and not lids.has(lid):
				lids.append(lid)
	if lids.is_empty():
		lids.append(Schema.first_level_id(project))
	for lid in lids:
		for kind in LEVEL_KINDS:
			keys.append("%s:%s" % [kind, str(lid)])
	return keys

static func _rect_arr(r: Rect2) -> Array:
	return [r.position.x, r.position.y, r.size.x, r.size.y]

static func _entities_for_level(project: Dictionary, collection: String, lid: String) -> Array:
	var out: Array = []
	for e in project.get(collection, []):
		if e is Dictionary and Schema.entity_level_id(project, collection, e) == lid:
			out.append(e)
	return out

static func _wall_geo(walls: Array) -> Array:
	## Geometry-only slice of walls: enough to recompute openings, framing, gables and floors.
	var out: Array = []
	for w in walls:
		if w is Dictionary:
			out.append([
				str(w.get("id", "")), w.get("a", []), w.get("b", []),
				float(w.get("thickness", 0.12)), float(w.get("height", 3.0)),
				str(w.get("kind", "interior")),
			])
	return out

static func _openings_on_wall_ids(project: Dictionary, ids: Dictionary) -> Array:
	var out: Array = []
	for o in project.get("openings", []):
		if o is Dictionary and ids.has(str(o.get("wallId", ""))):
			out.append(o)
	return out

static func _openings_for_level(project: Dictionary, lid: String) -> Array:
	var out: Array = []
	for o in project.get("openings", []):
		if o is Dictionary and Schema.entity_level_id(project, "openings", o) == lid:
			out.append(o)
	return out

static func _gable_openings(project: Dictionary, lid: String) -> Array:
	var out: Array = []
	for o in project.get("openings", []):
		if o is Dictionary and bool(o.get("gable", false)) and Schema.entity_level_id(project, "openings", o) == lid:
			out.append(o)
	return out

static func _service_anchor(project: Dictionary) -> Dictionary:
	## The wall the illustrative service routes are anchored to (w-feature, else the first
	## horizontal interior wall). Only that wall's line affects the services subtree.
	var walls: Array = project.get("walls", [])
	for w in walls:
		if w is Dictionary and str(w.get("id", "")) == "w-feature":
			return {"id": "w-feature", "a": w.get("a", []), "b": w.get("b", [])}
	for w in walls:
		if w is Dictionary and str(w.get("kind", "")) == "interior" and Geometry.is_horizontal(w):
			return {"id": str(w.get("id", "")), "a": w.get("a", []), "b": w.get("b", [])}
	return {}

static func _fingerprint_for(key: String, project: Dictionary, opts: Dictionary = {}) -> String:
	## Inputs each subtree depends on. A subtree is rebuilt only when its fingerprint changes.
	## 	walls:<level>        level + walls of the level + openings on those walls + exterior bounds
	## 	openings:<level>     level + wall geometry of the level + openings on the level
	## 	floors:<level>       level + rooms of the level + all wall geometry + exterior bounds
	## 	framing:<level>      level + wall geometry/openings of the level + stairs + exterior bounds + preview
	## 	stairs:<level>       level + stairs of the level + walls of the level + preview
	## 	roof:<level>         level + roofs/gable openings of the level + gable-end walls + exterior bounds + preview
	## 	deck:<level>         level + decks of the level + preview
	## 	services:<level>     level + the service anchor wall (w-feature or first interior wall) + mepNodes/mepRuns + preview
	## 	furnishings:<level>  level + furniture of the level + walls + decks + preview
	## 	foundation           levels + exterior bounds + deck polygons + preview
	var kind := str(key.get_slice(":", 0))
	var lid := str(key.get_slice(":", 1)) if key.contains(":") else ""
	var preview: bool = bool(opts.get("preview", false))
	var level: Dictionary = Schema.level_by_id(project, lid) if lid != "" else {}
	var ext: Array = _rect_arr(Geometry.exterior_bounds(project))
	var payload: Dictionary = {}
	match kind:
		"walls":
			var wl: Array = _entities_for_level(project, "walls", lid)
			var ids: Dictionary = {}
			for w in wl:
				ids[str(w.get("id", ""))] = true
			payload = {"level": level, "walls": wl, "openings": _openings_on_wall_ids(project, ids), "ext": ext, "first": lid == Schema.first_level_id(project)}
		"openings":
			payload = {"level": level, "walls": _wall_geo(_entities_for_level(project, "walls", lid)), "openings": _openings_for_level(project, lid)}
		"floors":
			payload = {"level": level, "rooms": _entities_for_level(project, "rooms", lid), "walls": _wall_geo(project.get("walls", [])), "ext": ext, "first": lid == Schema.first_level_id(project)}
		"framing":
			payload = {"level": level, "walls": _wall_geo(_entities_for_level(project, "walls", lid)), "openings": _openings_for_level(project, lid), "stairs": project.get("stairs", []), "ext": ext, "preview": preview}
		"stairs":
			payload = {"level": level, "stairs": _entities_for_level(project, "stairs", lid), "walls": _wall_geo(_entities_for_level(project, "walls", lid)), "preview": preview}
		"roof":
			var gable_walls: Array = []
			for w in _entities_for_level(project, "walls", lid):
				if ["w-east", "w-west"].has(str(w.get("id", ""))):
					gable_walls.append(w)
			payload = {"level": level, "roofs": _entities_for_level(project, "roofs", lid), "gable_walls": _wall_geo(gable_walls), "gables": _gable_openings(project, lid), "ext": ext, "preview": preview}
		"deck":
			payload = {"level": level, "decks": _entities_for_level(project, "decks", lid), "preview": preview}
		"services":
			payload = {"level": level, "anchor": _service_anchor(project), "mepNodes": _entities_for_level(project, "mepNodes", lid), "mepRuns": _entities_for_level(project, "mepRuns", lid), "preview": preview}
		"furnishings":
			payload = {"level": level, "furniture": _entities_for_level(project, "furniture", lid), "walls": _wall_geo(project.get("walls", [])), "decks": project.get("decks", []), "preview": preview}
		"foundation":
			var deck_polys: Array = []
			for d in project.get("decks", []):
				if d is Dictionary:
					deck_polys.append(d.get("polygon", []))
			payload = {"levels": project.get("levels", []), "ext": ext, "decks": deck_polys, "preview": preview}
		_:
			payload = {"key": key}
	return JSON.stringify(payload)

# ---------------------------------------------------------------------------
# Walls
# ---------------------------------------------------------------------------

static func _openings_on_wall(project: Dictionary, wall_id: String) -> Array:
	var out: Array = []
	for o in project.get("openings", []):
		if str(o.get("wallId", "")) == wall_id:
			out.append(o)
	out.sort_custom(func(a, b): return float(a.get("offset", 0.0)) < float(b.get("offset", 0.0)))
	return out

func _build_walls(container: Node3D, project: Dictionary, lid: String, level: Dictionary) -> Dictionary:
	var missing: Array = []
	var fy: float = Schema.level_elevation_m(level)
	var ext: Rect2 = Geometry.exterior_bounds(project)
	var center: Vector2 = ext.get_center()
	for w in project.get("walls", []):
		if Schema.entity_level_id(project, "walls", w) != lid:
			continue
		var wid := str(w.get("id", ""))
		var wname := str(w.get("name", wid))
		if not Geometry.is_orthogonal(w):
			missing.append("%s: angled walls are not supported in 3D." % wname)
			continue
		var a: Vector2 = Geometry.wall_a(w)
		var dir: Vector2 = Geometry.wall_dir(w)
		var normal := Vector2(dir.y, -dir.x)
		var mid: Vector2 = (Geometry.wall_a(w) + Geometry.wall_b(w)) * 0.5
		var to_center: Vector2 = center - mid
		var sign_in: float = 1.0 if to_center.dot(normal) >= 0.0 else -1.0
		var n_in: Vector2 = normal * sign_in
		var n_out: Vector2 = -n_in
		var t: float = float(w.get("thickness", 0.12))
		var height: float = float(w.get("height", 3.0))
		var ops: Array = _openings_on_wall(project, wid)
		var is_ext: bool = str(w.get("kind", "interior")) == "exterior"
		if is_ext:
			var ext_mat := str(w.get("exteriorMaterial", "cedar"))
			_build_wall_side(container, w, ops, n_out, n_out * (t * 0.25), t * 0.5, ext_mat, {}, LYR_ENVELOPE, "wall", wid, true, height, a, dir, fy)
			var int_mat := str(w.get("interiorMaterial", "plaster"))
			_build_wall_side(container, w, ops, n_in, n_in * (t * 0.25), t * 0.5, int_mat, {}, LYR_FINISHES, "wall", wid, true, height, a, dir, fy)
		else:
			var int_mat2 := str(w.get("interiorMaterial", "plaster"))
			var accent: Dictionary = w.get("accent", {})
			_build_wall_side(container, w, ops, n_in, n_in * (t * 0.25), t * 0.5, int_mat2, accent, LYR_FINISHES, "wall", wid, true, height, a, dir, fy)
			_build_wall_side(container, w, ops, n_out, n_out * (t * 0.25), t * 0.5, str(w.get("exteriorMaterial", "plaster")), {}, LYR_FINISHES, "wall", wid, true, height, a, dir, fy)
	# Corner boards for the cedar envelope (first level only).
	if lid == Schema.first_level_id(project):
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				var x: float = ext.position.x if sx < 0.0 else ext.end.x
				var z: float = ext.position.y if sz < 0.0 else ext.end.y
				Kit.box(container, Vector3(0.1, 3.02, 0.1), Vector3(x + sx * 0.085, fy + 1.51, z + sz * 0.085), "cedar-dark", LYR_ENVELOPE, false, "wall", "w-north", false)
	return {"members": [], "missing": missing, "extra": []}

func _build_wall_side(container: Node3D, wall: Dictionary, ops: Array, side: Vector2, off: Vector2, thick: float, base_mat: String, accent: Dictionary, layer: String, kind: String, wid: String, pickable: bool, height: float, a: Vector2, dir: Vector2, fy: float) -> void:
	var length: float = Geometry.wall_len(wall)
	var spans: Array = []
	for o in ops:
		var sp: Vector2 = Geometry.opening_span(o)
		spans.append({"s0": sp.x, "s1": sp.y, "sill": float(o.get("sill", 0.0)), "top": float(o.get("sill", 0.0)) + float(o.get("height", 1.0))})
	spans.sort_custom(func(x, y): return float(x["s0"]) < float(y["s0"]))
	var cursor: float = 0.0
	for sp in spans:
		if float(sp["s0"]) > cursor + 0.005:
			_emit_wall_piece(container, a, dir, side, off, thick, cursor, float(sp["s0"]), 0.0, height, base_mat, accent, layer, kind, wid, pickable, fy)
		var s0: float = clampf(float(sp["s0"]), 0.0, length)
		var s1: float = clampf(float(sp["s1"]), 0.0, length)
		if float(sp["sill"]) > 0.025:
			_emit_wall_piece(container, a, dir, side, off, thick, s0, s1, 0.0, float(sp["sill"]), base_mat, accent, layer, kind, wid, pickable, fy)
		if float(sp["top"]) < height - 0.005:
			_emit_wall_piece(container, a, dir, side, off, thick, s0, s1, float(sp["top"]), height, base_mat, accent, layer, kind, wid, pickable, fy)
		cursor = maxf(cursor, float(sp["s1"]))
	if cursor < length - 0.005:
		_emit_wall_piece(container, a, dir, side, off, thick, cursor, length, 0.0, height, base_mat, accent, layer, kind, wid, pickable, fy)

func _emit_wall_piece(container: Node3D, a: Vector2, dir: Vector2, side: Vector2, off: Vector2, thick: float, s0: float, s1: float, y0: float, y1: float, base_mat: String, accent: Dictionary, layer: String, kind: String, wid: String, pickable: bool, fy: float) -> void:
	if s1 - s0 < 0.004 or y1 - y0 < 0.004:
		return
	var cuts: Array = [s0, s1]
	if not accent.is_empty():
		var af: float = float(accent.get("from", -999.0))
		var at: float = float(accent.get("to", -999.0))
		for v in [af, at]:
			if float(v) > s0 + 0.004 and float(v) < s1 - 0.004:
				cuts.append(float(v))
	cuts.sort()
	for i in range(cuts.size() - 1):
		var p0: float = float(cuts[i])
		var p1: float = float(cuts[i + 1])
		if p1 - p0 < 0.003:
			continue
		var mat := base_mat
		if not accent.is_empty():
			var mid_s: float = (p0 + p1) * 0.5
			if mid_s >= float(accent.get("from", -999.0)) and mid_s <= float(accent.get("to", -999.0)):
				mat = str(accent.get("material", base_mat))
		var mid: Vector2 = a + dir * ((p0 + p1) * 0.5) + off
		var cy: float = fy + (y0 + y1) * 0.5
		if Geometry.is_horizontal({"a": [a.x, a.y], "b": [a.x + dir.x, a.y + dir.y]}):
			Kit.box(container, Vector3(p1 - p0, y1 - y0, thick), Vector3(mid.x, cy, mid.y), mat, layer, false, kind, wid, pickable)
		else:
			Kit.box(container, Vector3(thick, y1 - y0, p1 - p0), Vector3(mid.x, cy, mid.y), mat, layer, false, kind, wid, pickable)

# ---------------------------------------------------------------------------
# Windows, doors and sliders
# ---------------------------------------------------------------------------

static func _local_pos(a: Vector2, dir: Vector2, normal: Vector2, s: float, n: float, y: float) -> Vector3:
	var p: Vector2 = a + dir * s + normal * n
	return Vector3(p.x, y, p.y)

func _local_box(container: Node3D, a: Vector2, dir: Vector2, normal: Vector2, s: float, n: float, y: float, size_s: float, size_n: float, size_y: float, mat: String, layer: String, kind: String, oid: String, pickable: bool, roof: bool = false, shadow: bool = true) -> MeshInstance3D:
	var pos: Vector3 = _local_pos(a, dir, normal, s, n, y)
	if absf(dir.x) > 0.5:
		return Kit.box(container, Vector3(size_s, size_y, size_n), pos, mat, layer, roof, kind, oid, pickable, Vector3.ZERO, shadow)
	return Kit.box(container, Vector3(size_n, size_y, size_s), pos, mat, layer, roof, kind, oid, pickable, Vector3.ZERO, shadow)

func _build_openings(container: Node3D, project: Dictionary, lid: String, level: Dictionary) -> Dictionary:
	var missing: Array = []
	var fy: float = Schema.level_elevation_m(level)
	for o in project.get("openings", []):
		if Schema.entity_level_id(project, "openings", o) != lid:
			continue
		var oid := str(o.get("id", ""))
		var wall: Dictionary = Geometry.find_wall(project, str(o.get("wallId", "")))
		if wall.is_empty() or not Geometry.is_orthogonal(wall):
			missing.append("%s: opening has no usable wall." % str(o.get("label", oid)))
			continue
		var a: Vector2 = Geometry.wall_a(wall)
		var dir: Vector2 = Geometry.wall_dir(wall)
		var normal := Vector2(dir.y, -dir.x)
		var t: float = float(wall.get("thickness", 0.12))
		var off: float = float(o.get("offset", 0.0))
		var w: float = float(o.get("width", 0.9))
		var h: float = float(o.get("height", 1.2))
		var sill_y: float = fy + float(o.get("sill", 0.0))
		var top_y: float = sill_y + h
		var kind := str(o.get("kind", "window"))
		var frame := "charcoal-metal"
		var fd: float = t + 0.05
		var fw: float = 0.065
		# Frame: two jambs, head and sill/track.
		_local_box(container, a, dir, normal, off - w * 0.5 + fw * 0.5, 0.0, (sill_y + top_y) * 0.5, fw, fd, h, frame, LYR_ENVELOPE, "opening", oid, true)
		_local_box(container, a, dir, normal, off + w * 0.5 - fw * 0.5, 0.0, (sill_y + top_y) * 0.5, fw, fd, h, frame, LYR_ENVELOPE, "opening", oid, true)
		_local_box(container, a, dir, normal, off, 0.0, top_y - fw * 0.5, w, fd, fw, frame, LYR_ENVELOPE, "opening", oid, true)
		if kind == "window":
			_local_box(container, a, dir, normal, off, 0.0, sill_y + fw * 0.5, w, fd, fw, frame, LYR_ENVELOPE, "opening", oid, true)
			# Interior stool and exterior sill board.
			_local_box(container, a, dir, normal, off, -fd * 0.55, sill_y - 0.018, w + 0.1, 0.16, 0.036, "oak-furniture", LYR_FINISHES, "opening", oid, true, false, false)
		elif kind == "slider":
			_local_box(container, a, dir, normal, off, 0.0, sill_y + 0.028, w, fd + 0.03, 0.055, frame, LYR_ENVELOPE, "opening", oid, true)
			_local_box(container, a, dir, normal, off, 0.0, top_y - 0.035, w, fd + 0.03, 0.07, frame, LYR_ENVELOPE, "opening", oid, true)
		else:
			_local_box(container, a, dir, normal, off, 0.0, sill_y + 0.018, w, fd + 0.02, 0.036, frame, LYR_ENVELOPE, "opening", oid, true)
		# Clear glazed area.
		var gh: float = h - fw * 2.0
		var gy: float = (sill_y + top_y) * 0.5
		if kind == "door":
			var leaf_w: float = w - fw * 2.0 - 0.006
			var leaf_h: float = h - fw - 0.012
			var leaf_y: float = sill_y + leaf_h * 0.5 + 0.006
			_local_box(container, a, dir, normal, off, 0.0, leaf_y, leaf_w, 0.052, leaf_h, "cedar-dark", LYR_FINISHES, "opening", oid, true)
			if oid == "o-deck-door" or float(o.get("sill", 0.0)) > 0.15:
				_local_box(container, a, dir, normal, off, 0.028, sill_y + leaf_h * 0.64, leaf_w * 0.62, 0.018, leaf_h * 0.52, "glass", LYR_ENVELOPE, "opening", oid, true, false, false)
				_local_box(container, a, dir, normal, off, -0.028, sill_y + leaf_h * 0.64, leaf_w * 0.62, 0.018, leaf_h * 0.52, "glass", LYR_ENVELOPE, "opening", oid, true, false, false)
			else:
				_local_box(container, a, dir, normal, off, 0.03, sill_y + leaf_h * 0.3, leaf_w * 0.74, 0.012, leaf_h * 0.42, "oak-furniture", LYR_FINISHES, "opening", oid, true, false, false)
				_local_box(container, a, dir, normal, off, 0.03, sill_y + leaf_h * 0.74, leaf_w * 0.74, 0.012, leaf_h * 0.36, "oak-furniture", LYR_FINISHES, "opening", oid, true, false, false)
			var hand_side: float = off - leaf_w * 0.35 if str(o.get("hinge", "start")) == "start" else off + leaf_w * 0.35
			for nb in [-0.045, 0.045]:
				_local_box(container, a, dir, normal, hand_side, nb, sill_y + 1.02, 0.13, 0.024, 0.024, "brass", LYR_FINISHES, "opening", oid, true, false, false)
				Kit.beam_between(container, _local_pos(a, dir, normal, hand_side, nb, sill_y + 1.02), _local_pos(a, dir, normal, hand_side, 0.03 * signf(nb), sill_y + 1.02), 0.012, "brass", LYR_FINISHES, false, "opening", oid, true, 8, false)
		elif kind == "slider":
			var panels: int = maxi(2, int(round(w / 0.95)))
			var pw: float = w / float(panels)
			for i in panels:
				var ps: float = off - w * 0.5 + pw * (float(i) + 0.5)
				var n_off: float = 0.024 if i % 2 == 0 else -0.024
				_local_box(container, a, dir, normal, ps, n_off, gy, pw - 0.035, 0.02, gh, "glass", LYR_ENVELOPE, "opening", oid, true, false, false)
				_local_box(container, a, dir, normal, ps - pw * 0.5 + 0.028, 0.0, gy, 0.056, 0.085, gh, frame, LYR_ENVELOPE, "opening", oid, true)
				if i < panels - 1:
					_local_box(container, a, dir, normal, ps + pw * 0.5, 0.0, gy, 0.056, 0.085, gh, frame, LYR_ENVELOPE, "opening", oid, true)
				_local_box(container, a, dir, normal, ps, 0.0, gy + gh * 0.5 + 0.026, pw, 0.085, 0.052, frame, LYR_ENVELOPE, "opening", oid, true)
				_local_box(container, a, dir, normal, ps, 0.0, gy - gh * 0.5 - 0.026, pw, 0.085, 0.052, frame, LYR_ENVELOPE, "opening", oid, true)
			var handle_s: float = off - pw * 0.5 + 0.06
			_local_box(container, a, dir, normal, handle_s, -0.06, sill_y + 1.02, 0.03, 0.03, 0.34, "brass", LYR_ENVELOPE, "opening", oid, true, false, false)
		else:
			# Glazing pane slightly inset.
			_local_box(container, a, dir, normal, off, 0.0, gy, w - fw * 2.0, 0.02, gh, "glass", LYR_ENVELOPE, "opening", oid, true, false, false)
			var inner_w: float = w - fw * 2.0
			var mullions: int = 0 if inner_w < 1.35 else maxi(1, int(round(inner_w / 1.15)))
			for i in mullions:
				var ms: float = off - inner_w * 0.5 + inner_w * float(i + 1) / float(mullions + 1)
				_local_box(container, a, dir, normal, ms, 0.0, gy, 0.048, 0.075, gh, frame, LYR_ENVELOPE, "opening", oid, true)
			if h >= 1.85:
				_local_box(container, a, dir, normal, off, 0.0, top_y - minf(0.72, h * 0.32), inner_w, 0.075, 0.055, frame, LYR_ENVELOPE, "opening", oid, true)
			# A casing trim around the frame in cedar adds depth on the facade.
			_local_box(container, a, dir, normal, off - w * 0.5 - 0.035, 0.0, gy, 0.07, t + 0.1, h + 0.14, "cedar-dark", LYR_ENVELOPE, "opening", oid, true)
			_local_box(container, a, dir, normal, off + w * 0.5 + 0.035, 0.0, gy, 0.07, t + 0.1, h + 0.14, "cedar-dark", LYR_ENVELOPE, "opening", oid, true)
			_local_box(container, a, dir, normal, off, 0.0, top_y + 0.05, w + 0.14, t + 0.1, 0.08, "cedar-dark", LYR_ENVELOPE, "opening", oid, true)
	return {"members": [], "missing": missing, "extra": []}

# ---------------------------------------------------------------------------
# Floors (room floor cells and subfloor sheet)
# ---------------------------------------------------------------------------

func _build_floors(container: Node3D, project: Dictionary, lid: String, level: Dictionary) -> Dictionary:
	var missing: Array = []
	var fy: float = Schema.level_elevation_m(level)
	var comp: Dictionary = Geometry.compute_rooms(project)
	var rooms: Array = comp.get("rooms", [])
	var room_level: Dictionary = {}
	for r0 in project.get("rooms", []):
		if r0 is Dictionary:
			room_level[str(r0.get("id", ""))] = Schema.entity_level_id(project, "rooms", r0)
	var level_rooms: Array = []
	for r in rooms:
		var rid0 := str(r.get("id", ""))
		if str(room_level.get(rid0, lid)) == lid:
			level_rooms.append(r)
	if level_rooms.is_empty():
		if lid == Schema.first_level_id(project):
			missing.append("Floor: room floor cells are not available for this layout.")
		return {"members": [], "missing": missing, "extra": []}
	for r in level_rooms:
		var rid := str(r.get("id", ""))
		var mat := str(r.get("floorMaterial", "oak-floor"))
		for cell_v in r.get("cells", []):
			var cell: Rect2 = cell_v
			var c: Vector2 = cell.get_center()
			Kit.box(container, Vector3(cell.size.x, 0.045, cell.size.y), Vector3(c.x, fy - 0.0225, c.y), mat, LYR_FINISHES, false, "room", rid, true)
	var ext: Rect2 = Geometry.exterior_bounds(project)
	var inner: Rect2 = ext.grow(-0.16)
	Kit.box(container, Vector3(inner.size.x, 0.06, inner.size.y), Vector3(inner.get_center().x, fy - 0.075, inner.get_center().y), "subfloor", LYR_FRAMING, false, "none", "", false)
	return {"members": [], "missing": missing, "extra": []}

# ---------------------------------------------------------------------------
# Furniture placement
# ---------------------------------------------------------------------------

static func _tag_descendants(node: Node, layer: String, kind: String, id: String, pickable: bool) -> void:
	for c in node.get_children():
		if c is GeometryInstance3D and not c.has_meta("hw_layer"):
			Kit.tag(c, layer, false, kind, id, pickable)
		_tag_descendants(c, layer, kind, id, pickable)

func _build_furniture(container: Node3D, project: Dictionary, lid: String, level: Dictionary) -> Dictionary:
	var missing: Array = []
	var extra: Array = []
	if bool(_opts.get("preview", false)):
		return {"members": [], "missing": missing, "extra": extra}
	var cworld: Dictionary = Collision.build(project)
	var fy: float = Schema.level_elevation_m(level)
	var first_lid: String = Schema.first_level_id(project)
	for item in project.get("furniture", []):
		if Schema.entity_level_id(project, "furniture", item) != lid:
			continue
		var fid := str(item.get("id", ""))
		var fname := str(item.get("name", fid))
		var px: float = float(item["position"][0])
		var pz: float = float(item["position"][1])
		var elev: float = float(item.get("elevation", 0.0))
		# The level floor height is the collision reference: furniture sits on its own floor
		# on upper levels and split levels, and on the solved floor height on the main level.
		var base: float = Collision.floor_height_at(cworld, Vector2(px, pz), fy)
		var asset_path := str(item.get("asset", ""))
		if asset_path != "" and not FileAccess.file_exists(asset_path):
			missing.append("Missing asset for %s: %s. A placeholder is shown; the project was not changed." % [fname, asset_path])
			var ph := Node3D.new()
			ph.name = "Missing_%s" % fid
			Kit.box(ph, Vector3(float(item.get("width", 0.5)), 0.55, float(item.get("depth", 0.5))), Vector3(0, 0.28, 0), "missing", LYR_FURNISHINGS, false, "furniture", fid, true)
			ph.position = Vector3(px, base + elev, pz)
			ph.rotation.y = float(item.get("rotation", 0.0))
			# Placeholders stay direct children of HouseRoot (v1 behaviour); tracked for rebuilds.
			_root.add_child(ph)
			extra.append(ph)
			continue
		var cy: float
		if lid == first_lid:
			cy = RoofBuilder.ceiling_y(project, px, pz)
		else:
			cy = fy + Schema.level_ceiling_m(level)
		var context := {"ceiling_local": cy - (base + elev)}
		var item_root: Node3D = Furniture.build_item(item, context)
		item_root.position = Vector3(px, base + elev, pz)
		item_root.rotation.y = float(item.get("rotation", 0.0))
		container.add_child(item_root)
		_tag_descendants(item_root, LYR_FURNISHINGS, "furniture", fid, true)
	return {"members": [], "missing": missing, "extra": extra}

# ---------------------------------------------------------------------------
# Bounds helper
# ---------------------------------------------------------------------------

static func _collect_aabbs(node: Node, xf: Transform3D, out: Array) -> void:
	var local: Transform3D = xf
	if node is Node3D:
		local = xf * (node as Node3D).transform
	if node is GeometryInstance3D:
		var aabb := AABB()
		if node is MultiMeshInstance3D:
			var mm: MultiMesh = (node as MultiMeshInstance3D).multimesh
			if mm != null:
				aabb = mm.get_aabb()
		elif node is MeshInstance3D:
			var mesh: Mesh = (node as MeshInstance3D).mesh
			if mesh != null:
				aabb = mesh.get_aabb()
		if aabb.size.length_squared() > 0.0:
			out.append([local, aabb])
	for c in node.get_children():
		_collect_aabbs(c, local, out)

static func _content_aabb(root: Node3D) -> AABB:
	## Root-relative AABB of all meshes under root (root is at the origin of its parent).
	var items: Array = []
	_collect_aabbs(root, Transform3D.IDENTITY, items)
	if items.is_empty():
		return AABB()
	var has: bool = false
	var mn := Vector3.ZERO
	var mx := Vector3.ZERO
	for it in items:
		var xf: Transform3D = it[0]
		var bb: AABB = it[1]
		for i in 8:
			var corner: Vector3 = bb.position + Vector3(
				bb.size.x if (i & 1) != 0 else 0.0,
				bb.size.y if (i & 2) != 0 else 0.0,
				bb.size.z if (i & 4) != 0 else 0.0)
			var p: Vector3 = xf * corner
			if not has:
				mn = p
				mx = p
				has = true
			else:
				mn = Vector3(minf(mn.x, p.x), minf(mn.y, p.y), minf(mn.z, p.z))
				mx = Vector3(maxf(mx.x, p.x), maxf(mx.y, p.y), maxf(mx.z, p.z))
	if not has:
		return AABB()
	return AABB(mn, mx - mn)
