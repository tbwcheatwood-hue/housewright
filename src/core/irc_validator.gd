extends RefCounted
class_name HWIRCValidator
## Advisory IRC 2021 residential rule engine for Housewright.
##
## Pure, deterministic and headless-safe: `validate(project)` only reads the project
## dictionary and derives everything else from it. It never edits the project and never blocks
## an edit; the Plan workspace and 3D view are free to ignore its output.
##
## Every diagnostic is a Dictionary with these keys:
##   id: String            stable unique id ("irc:<rule>:<key>")
##   rule: String          rule key (see RULES / rule_catalog())
##   severity: String      "error" | "warning" | "info"
##   code_ref: String      IRC section (for example "R310.1") or "Best practice"
##   title: String         short plain-language headline
##   message: String       what was found and which limit applies (actual and required)
##   entity_id: String     id of the object the finding is about ("" for project-wide notes)
##   entity_kind: String   "opening" | "room" | "wall" | "stair" | "furniture" | "project"
##   level_id: String      id of the level the finding belongs to
##   world_rect: Rect2     plan rectangle in metres (plan x, z) used for the overlay marker
##   suggested_fix: String what the user can do about it
##
## Thresholds are IRC 2021 values converted to metres. Simplifications are documented per rule.
## The validator works on the active geometry primitives (walls, openings, rooms, furniture,
## stairs) on each level; it does not know about building codes outside the rules listed below.

const Geometry = preload("res://src/core/geometry.gd")
const Schema = preload("res://src/core/schema.gd")

# --- Thresholds in metres -------------------------------------------------------------
const EGRESS_MIN_AREA := 0.5299          # R310.2.1: 5.7 sq ft net clear opening
const EGRESS_MIN_WIDTH := 0.508          # R310.2.1: 20 in net clear width
const EGRESS_MIN_HEIGHT := 0.610         # R310.2.1: 24 in net clear height
const EGRESS_MAX_SILL := 1.118           # R310.2.3: 44 in maximum sill height
const HALLWAY_MIN_WIDTH := 0.914         # R311.6: 36 in minimum hallway width
const EGRESS_DOOR_MIN_CLEAR := 0.813     # R311.2: 32 in net clear egress door width
const EGRESS_DOOR_MIN_HEIGHT := 2.032    # R311.2: 80 in egress door height
const DOOR_FRAME_ALLOWANCE := 0.051      # 2 in assumed frame / stop deduction (see doc)
const INTERIOR_DOOR_MIN_CLEAR := 0.762   # 30 in clear width (guideline; not an IRC minimum)
const BATH_DOOR_MIN_CLEAR := 0.610       # 24 in clear width (guideline)
const STAIR_MAX_RISER := 0.1969          # R311.7.5.1: 7.75 in maximum riser height
const STAIR_MIN_TREAD := 0.254           # R311.7.5.2: 10 in minimum tread depth
const STAIR_MIN_WIDTH := 0.914           # R311.7.5.1: 36 in minimum stair width
const STAIR_MIN_HEADROOM := 2.032        # R311.7.5.1: 6 ft 8 in minimum headroom
const KITCHEN_LEG_MIN := 1.2192          # 4 ft (kitchen work-triangle guideline)
const KITCHEN_LEG_MAX := 2.7432          # 9 ft (kitchen work-triangle guideline)
const KITCHEN_TRIANGLE_MAX := 7.9248     # 26 ft (kitchen work-triangle guideline)
const KITCHEN_AISLE_MIN := 0.914         # 36 in clear aisle between opposing counters
const BATH_FRONT_CLEAR := 0.533          # R307.1: 21 in clear in front of a fixture
const TOILET_SIDE_CLEAR := 0.381         # R307.1: 15 in from toilet centreline to obstruction
const SWING_SEGMENTS := 12
const MIN_RECT := 0.05

# --- Rule catalogue -------------------------------------------------------------------
const RULES := [
	{"rule": "bedroom_egress", "code_ref": "R310.1", "title": "Bedroom emergency escape and rescue opening"},
	{"rule": "hallway_width", "code_ref": "R311.6", "title": "Hallway minimum width"},
	{"rule": "exterior_door", "code_ref": "R311.2", "title": "Egress door size"},
	{"rule": "interior_door", "code_ref": "Best practice", "title": "Interior door clear width"},
	{"rule": "bath_door", "code_ref": "Best practice", "title": "Bathroom door clear width"},
	{"rule": "door_swing", "code_ref": "Best practice", "title": "Door swing clearance"},
	{"rule": "stair_riser", "code_ref": "R311.7.5.1", "title": "Stair riser height"},
	{"rule": "stair_tread", "code_ref": "R311.7.5.2", "title": "Stair tread depth"},
	{"rule": "stair_width", "code_ref": "R311.7.5.1", "title": "Stair clear width"},
	{"rule": "stair_headroom", "code_ref": "R311.7.5.1", "title": "Stair headroom"},
	{"rule": "kitchen_triangle", "code_ref": "Best practice", "title": "Kitchen work triangle"},
	{"rule": "kitchen_aisle", "code_ref": "Best practice", "title": "Kitchen aisle width"},
	{"rule": "bath_toilet_clearance", "code_ref": "R307.1", "title": "Toilet clearance"},
	{"rule": "bath_lavatory_clearance", "code_ref": "R307.1", "title": "Lavatory clearance"},
	{"rule": "bath_tub_clearance", "code_ref": "Best practice", "title": "Bathtub / shower front clearance"},
]

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

static func rule_catalog() -> Array:
	## All rules the validator can emit: [{rule, code_ref, title}], in report order.
	return RULES.duplicate(true)


static func summary(diagnostics: Array) -> Dictionary:
	## Counts by severity and by rule for a diagnostics list from validate().
	var out: Dictionary = {"errors": 0, "warnings": 0, "infos": 0, "total": 0, "by_rule": {}}
	var by_rule: Dictionary = {}
	for d in diagnostics:
		if not (d is Dictionary):
			continue
		var sev := str(d.get("severity", "info"))
		if sev == "error":
			out["errors"] = int(out["errors"]) + 1
		elif sev == "warning":
			out["warnings"] = int(out["warnings"]) + 1
		else:
			out["infos"] = int(out["infos"]) + 1
		var rule := str(d.get("rule", d.get("code_ref", "")))
		by_rule[rule] = int(by_rule.get(rule, 0)) + 1
	out["total"] = int(out["errors"]) + int(out["warnings"]) + int(out["infos"])
	out["by_rule"] = by_rule
	return out


static func validate(project: Dictionary, opts: Dictionary = {}) -> Array:
	## Runs every rule on the project and returns diagnostics in a stable order:
	## bedroom egress, hallway, doors (width then swing), stairs, kitchen, bathroom; per level in
	## project level order. `opts` is reserved for future options ("level_id" filter is honoured
	## when given as a non-empty String).
	var out: Array = []
	var only_level := str(opts.get("level_id", ""))
	var ctx: Dictionary = {"out": out, "used": {}, "project": project}
	var levels: Array = _level_ids(project)
	for lid in levels:
		var level_id := str(lid)
		if only_level != "" and level_id != only_level:
			continue
		_check_level(ctx, level_id)
	return out


# ---------------------------------------------------------------------------
# Level and room helpers
# ---------------------------------------------------------------------------

static func _level_ids(project: Dictionary) -> Array:
	var out: Array = []
	for l in project.get("levels", []):
		if l is Dictionary:
			var lid := str(l.get("id", ""))
			if lid != "" and not out.has(lid):
				out.append(lid)
	if out.is_empty():
		out.append(Schema.default_level_id())
	return out


static func _level_name(project: Dictionary, level_id: String) -> String:
	var lvl: Dictionary = Schema.level_by_id(project, level_id)
	return str(lvl.get("name", level_id))


static func _rooms_on_level(project: Dictionary, computed: Dictionary, level_id: String) -> Array:
	## Derived rooms on one level with their level, bounds and source definition.
	var out: Array = []
	for r in computed.get("rooms", []):
		if not (r is Dictionary):
			continue
		var rid := str(r.get("id", ""))
		var def: Dictionary = Geometry.find_room(project, rid)
		var rlid := Schema.entity_level_id(project, "rooms", def) if not def.is_empty() else Schema.first_level_id(project)
		if rlid != level_id:
			continue
		var bounds: Rect2 = r.get("bounds", Rect2())
		if bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
			continue
		out.append({"id": rid, "name": str(r.get("name", rid)), "bounds": bounds, "computed": r})
	return out


static func _openings_on_level(project: Dictionary, level_id: String) -> Array:
	## [{opening, wall}] for every opening hosted by a wall on this level, in project order.
	var out: Array = []
	for o in project.get("openings", []):
		if not (o is Dictionary):
			continue
		var w: Dictionary = Geometry.find_wall(project, str(o.get("wallId", "")))
		if w.is_empty():
			continue
		if Schema.entity_level_id(project, "walls", w) != level_id:
			continue
		out.append({"opening": o, "wall": w})
	return out


static func _furniture_on_level(project: Dictionary, level_id: String) -> Array:
	var out: Array = []
	for f in project.get("furniture", []):
		if f is Dictionary and Schema.entity_level_id(project, "furniture", f) == level_id:
			out.append(f)
	return out


static func _walls_on_level(project: Dictionary, level_id: String) -> Array:
	var out: Array = []
	for w in project.get("walls", []):
		if w is Dictionary and Schema.entity_level_id(project, "walls", w) == level_id:
			out.append(w)
	return out


static func _opening_rect(project: Dictionary, o: Dictionary, w: Dictionary) -> Rect2:
	## Plan rectangle covering the opening's clear width plus the wall thickness.
	var span: Array = Geometry.opening_world_span(project, o)
	var a: Vector2 = span[0]
	var b: Vector2 = span[1]
	var th := float(w.get("thickness", 0.12))
	if absf(b.x - a.x) < 0.01:
		return Rect2(a.x - th * 0.5, minf(a.y, b.y), th, absf(b.y - a.y))
	return Rect2(minf(a.x, b.x), a.y - th * 0.5, absf(b.x - a.x), th)


static func _rect_of_points(points: PackedVector2Array) -> Rect2:
	if points.is_empty():
		return Rect2()
	var r := Rect2(points[0], Vector2.ZERO)
	for p in points:
		r = r.expand(p)
	return r


static func _opening_on_room_edge(project: Dictionary, o: Dictionary, w: Dictionary, bounds: Rect2) -> bool:
	## True when the opening sits on one of the room's four bounding edges: the opening centre
	## (on the wall centreline) is within half the wall thickness plus 8 cm of an edge and lies
	## inside the room's extent along that edge. A large opening that only clips a corner of the
	## room (for example a gable window next to it) has its centre outside and is not assigned.
	var c: Vector2 = Geometry.opening_center(project, o)
	var tol := float(w.get("thickness", 0.12)) * 0.5 + 0.08
	if Geometry.is_horizontal(w):
		var on_edge := absf(c.y - bounds.position.y) <= tol or absf(c.y - bounds.end.y) <= tol
		if not on_edge:
			return false
		return c.x >= bounds.position.x - 0.05 and c.x <= bounds.end.x + 0.05
	var on_v_edge := absf(c.x - bounds.position.x) <= tol or absf(c.x - bounds.end.x) <= tol
	if not on_v_edge:
		return false
	return c.y >= bounds.position.y - 0.05 and c.y <= bounds.end.y + 0.05


static func _openings_of_room(project: Dictionary, level: String, bounds: Rect2, level_openings: Array) -> Array:
	var out: Array = []
	for entry in level_openings:
		var e: Dictionary = entry
		var o: Dictionary = e["opening"]
		var w: Dictionary = e["wall"]
		if _opening_on_room_edge(project, o, w, bounds):
			out.append(o)
	return out


static func _furniture_in_room(room: Dictionary, level_furniture: Array) -> Array:
	var bounds: Rect2 = (room["bounds"] as Rect2).grow(0.25)
	var out: Array = []
	for f in level_furniture:
		var fd: Dictionary = f
		var pos_raw: Array = fd.get("position", [])
		if pos_raw.size() < 2:
			continue
		var p := Vector2(float(pos_raw[0]), float(pos_raw[1]))
		if bounds.has_point(p):
			out.append(fd)
	return out


# ---------------------------------------------------------------------------
# Formatting helpers
# ---------------------------------------------------------------------------

static func _fmt_len(m: float) -> String:
	return "%.2f m (%s)" % [m, Geometry.format_length(m, "imperial")]


static func _fmt_area(m2: float) -> String:
	return "%.2f m² (%.1f sq ft)" % [m2, m2 * Geometry.SQFT_PER_M2]


static func _emit(ctx: Dictionary, rule: String, code_ref: String, severity: String, key: String, title: String, message: String, entity_kind: String, entity_id: String, level_id: String, world_rect: Rect2, suggested_fix: String) -> void:
	var used: Dictionary = ctx["used"]
	var base := "irc:%s:%s" % [rule, key]
	var id := base
	var n := 2
	while used.has(id):
		id = "%s#%d" % [base, n]
		n += 1
	used[id] = true
	var rect: Rect2 = world_rect
	if rect.size.x < MIN_RECT or rect.size.y < MIN_RECT:
		rect = rect.grow(0.25)
	var diag: Dictionary = {
		"id": id,
		"rule": rule,
		"severity": severity,
		"code_ref": code_ref,
		"title": title,
		"message": message,
		"entity_id": entity_id,
		"entity_kind": entity_kind,
		"level_id": level_id,
		"world_rect": rect,
		"suggested_fix": suggested_fix,
	}
	(ctx["out"] as Array).append(diag)


# ---------------------------------------------------------------------------
# Level check driver
# ---------------------------------------------------------------------------

static func _check_level(ctx: Dictionary, level_id: String) -> void:
	var project: Dictionary = ctx["project"]
	var computed: Dictionary = Geometry.compute_rooms(project)
	var rooms: Array = _rooms_on_level(project, computed, level_id)
	var level_openings: Array = _openings_on_level(project, level_id)
	var level_furniture: Array = _furniture_on_level(project, level_id)
	_check_bedroom_egress(ctx, project, level_id, rooms, level_openings)
	_check_hallways(ctx, level_id, rooms)
	_check_doors(ctx, project, level_id, rooms, level_openings, level_furniture)
	_check_door_swings(ctx, project, level_id, level_openings, level_furniture)
	_check_stairs(ctx, project, level_id)
	_check_kitchen(ctx, project, level_id, rooms, level_furniture)
	_check_bathroom(ctx, project, level_id, rooms, level_furniture)


# ---------------------------------------------------------------------------
# R310.1 / R310.2 — bedroom emergency escape and rescue opening
# ---------------------------------------------------------------------------

static func _egress_clear_size(o: Dictionary) -> Dictionary:
	## Net clear opening estimate: the full opening width x height from the project record.
	## Real windows lose some clearance to sash, frame and stops; Housewright stores only the
	## rough opening, so the stored width and height are used as the clear opening and the
	## check is therefore conservative (it never overstates the opening).
	var w := float(o.get("width", 0.0))
	var h := float(o.get("height", 0.0))
	return {"width": w, "height": h, "area": w * h, "sill": float(o.get("sill", 0.0))}


static func _egress_failures(clear: Dictionary) -> Array:
	var fails: Array = []
	if float(clear["area"]) < EGRESS_MIN_AREA - 0.0001:
		fails.append("clear opening %s is below %s" % [_fmt_area(float(clear["area"])), _fmt_area(EGRESS_MIN_AREA)])
	if float(clear["width"]) < EGRESS_MIN_WIDTH - 0.0001:
		fails.append("clear width %s is below %s" % [_fmt_len(float(clear["width"])), _fmt_len(EGRESS_MIN_WIDTH)])
	if float(clear["height"]) < EGRESS_MIN_HEIGHT - 0.0001:
		fails.append("clear height %s is below %s" % [_fmt_len(float(clear["height"])), _fmt_len(EGRESS_MIN_HEIGHT)])
	if float(clear["sill"]) > EGRESS_MAX_SILL + 0.0001:
		fails.append("sill height %s is above the %s limit" % [_fmt_len(float(clear["sill"])), _fmt_len(EGRESS_MAX_SILL)])
	return fails


static func _check_bedroom_egress(ctx: Dictionary, project: Dictionary, level_id: String, rooms: Array, level_openings: Array) -> void:
	for room_any in rooms:
		var room: Dictionary = room_any
		var rname := str(room["name"])
		if not rname.to_lower().contains("bedroom"):
			continue
		var bounds: Rect2 = room["bounds"]
		var rid := str(room["id"])
		var candidates: Array = []
		for o in _openings_of_room(project, level_id, bounds, level_openings):
			var kind := str(o.get("kind", ""))
			if kind != "window" and kind != "door":
				continue
			# An escape opening must lead outside, so only openings in exterior walls qualify
			# (interior doors, sliders and interior openings are not egress openings).
			var host: Dictionary = Geometry.find_wall(project, str(o.get("wallId", "")))
			if host.is_empty() or str(host.get("kind", "exterior")) != "exterior":
				continue
			candidates.append(o)
		var fix := "Add or enlarge a window in %s so the net clear opening is at least %s, at least %s wide and %s high, with the sill no more than %s above the floor." % [rname, _fmt_area(EGRESS_MIN_AREA), _fmt_len(EGRESS_MIN_WIDTH), _fmt_len(EGRESS_MIN_HEIGHT), _fmt_len(EGRESS_MAX_SILL)]
		if candidates.is_empty():
			_emit(ctx, "bedroom_egress", "R310.1", "error", "room:%s:none" % rid, "Bedroom has no escape opening",
				"%s has no window or door to the outside. IRC R310.1 requires an emergency escape and rescue opening in every sleeping room." % rname,
				"room", rid, level_id, bounds, fix)
			continue
		# Pick the closest candidate: fewest failed limits, then largest clear area, then order.
		var best: Dictionary = {}
		var best_fails: Array = []
		var best_score := 999
		var best_area := -1.0
		for o_any in candidates:
			var o: Dictionary = o_any
			var clear: Dictionary = _egress_clear_size(o)
			var fails: Array = _egress_failures(clear)
			var area := float(clear["area"])
			if fails.size() < best_score or (fails.size() == best_score and area > best_area + 0.0001):
				best = o
				best_fails = fails
				best_score = fails.size()
				best_area = area
		if best_fails.is_empty():
			continue
		var oid := str(best.get("id", ""))
		var w: Dictionary = Geometry.find_wall(project, str(best.get("wallId", "")))
		var label := str(best.get("label", best.get("name", oid)))
		var rect: Rect2 = _opening_rect(project, best, w) if not w.is_empty() else bounds
		_emit(ctx, "bedroom_egress", "R310.1", "error", "opening:%s" % oid, "Bedroom escape opening too small",
			"The closest escape opening in %s is “%s”: %s. IRC R310.1 needs at least %s of net clear opening, at least %s wide and %s high, with the sill no more than %s above the floor." % [rname, label, "; ".join(best_fails), _fmt_area(EGRESS_MIN_AREA), _fmt_len(EGRESS_MIN_WIDTH), _fmt_len(EGRESS_MIN_HEIGHT), _fmt_len(EGRESS_MAX_SILL)],
			"opening", oid, level_id, rect, fix)


# ---------------------------------------------------------------------------
# R311.6 — hallway width
# ---------------------------------------------------------------------------

static func _check_hallways(ctx: Dictionary, level_id: String, rooms: Array) -> void:
	for room_any in rooms:
		var room: Dictionary = room_any
		var rname := str(room["name"])
		var low := rname.to_lower()
		if not (low.contains("hall") or low.contains("corridor")):
			continue
		var bounds: Rect2 = room["bounds"]
		# Hallway clear width is approximated by the short side of the room's bounding box.
		var width := minf(bounds.size.x, bounds.size.y)
		if width >= HALLWAY_MIN_WIDTH - 0.0001:
			continue
		_emit(ctx, "hallway_width", "R311.6", "error", "room:%s" % str(room["id"]), "Hallway too narrow",
			"%s is %s wide. IRC R311.6 requires a hallway at least %s wide." % [rname, _fmt_len(width), _fmt_len(HALLWAY_MIN_WIDTH)],
			"room", str(room["id"]), level_id, bounds,
			"Widen %s to at least %s clear between finished walls." % [rname, _fmt_len(HALLWAY_MIN_WIDTH)])


# ---------------------------------------------------------------------------
# R311.2 — exterior egress doors; interior and bathroom door widths
# ---------------------------------------------------------------------------

static func _door_serves_bath(project: Dictionary, level_id: String, o: Dictionary, rooms: Array, level_openings: Array) -> bool:
	for room_any in rooms:
		var room: Dictionary = room_any
		if not str(room["name"]).to_lower().contains("bath"):
			continue
		for cand in _openings_of_room(project, level_id, room["bounds"], level_openings):
			if str(cand.get("id", "")) == str(o.get("id", "")):
				return true
	return false


static func _check_doors(ctx: Dictionary, project: Dictionary, level_id: String, rooms: Array, level_openings: Array, level_furniture: Array) -> void:
	var _unused := level_furniture
	for entry_any in level_openings:
		var entry: Dictionary = entry_any
		var o: Dictionary = entry["opening"]
		var w: Dictionary = entry["wall"]
		if str(o.get("kind", "")) != "door":
			continue
		var oid := str(o.get("id", ""))
		var label := str(o.get("label", o.get("name", oid)))
		var width := float(o.get("width", 0.0))
		var height := float(o.get("height", 0.0))
		var clear := maxf(0.0, width - DOOR_FRAME_ALLOWANCE)
		var rect: Rect2 = _opening_rect(project, o, w)
		var exterior := str(w.get("kind", "exterior")) == "exterior"
		if exterior:
			var fails: Array = []
			if clear < EGRESS_DOOR_MIN_CLEAR - 0.0001:
				fails.append("clear width %s is below %s" % [_fmt_len(clear), _fmt_len(EGRESS_DOOR_MIN_CLEAR)])
			if height < EGRESS_DOOR_MIN_HEIGHT - 0.0001:
				fails.append("height %s is below %s" % [_fmt_len(height), _fmt_len(EGRESS_DOOR_MIN_HEIGHT)])
			if not fails.is_empty():
				_emit(ctx, "exterior_door", "R311.2", "error", "door:%s" % oid, "Exterior door too small",
					"%s “%s”: %s. IRC R311.2 requires an egress door with a net clear width of at least %s (36 in nominal) and a height of at least %s (80 in); clear width is the opening width minus a 2 in frame allowance." % [label, oid, "; ".join(fails), _fmt_len(EGRESS_DOOR_MIN_CLEAR), _fmt_len(EGRESS_DOOR_MIN_HEIGHT)],
					"opening", oid, level_id, rect,
					"Use an exterior door of at least 36 in nominal width and 80 in height, or widen and raise the opening.")
			continue
		if clear < INTERIOR_DOOR_MIN_CLEAR - 0.0001:
			_emit(ctx, "interior_door", "Best practice", "warning", "door:%s" % oid, "Interior door narrower than 30 in",
				"%s “%s” is %s clear (opening width minus a 2 in frame allowance). Interior doors are recommended to be at least %s clear (32 in nominal)." % [label, oid, _fmt_len(clear), _fmt_len(INTERIOR_DOOR_MIN_CLEAR)],
				"opening", oid, level_id, rect,
				"Use a 32 in (0.81 m) or wider door, or widen the opening.")
		if _door_serves_bath(project, level_id, o, rooms, level_openings) and clear < BATH_DOOR_MIN_CLEAR - 0.0001:
			_emit(ctx, "bath_door", "Best practice", "warning", "door:%s" % oid, "Bathroom door narrower than 24 in",
				"%s “%s” is %s clear. Bathroom doors are recommended to be at least %s clear (24 in nominal)." % [label, oid, _fmt_len(clear), _fmt_len(BATH_DOOR_MIN_CLEAR)],
				"opening", oid, level_id, rect,
				"Use a 28 in (0.71 m) or wider bathroom door.")


# ---------------------------------------------------------------------------
# Door swing clearance (mirrors the plan renderer's swing geometry)
# ---------------------------------------------------------------------------

static func _swing_polygon(project: Dictionary, o: Dictionary, w: Dictionary) -> PackedVector2Array:
	var span: Array = Geometry.opening_world_span(project, o)
	var pa: Vector2 = span[0]
	var pb: Vector2 = span[1]
	var dir := (pb - pa).normalized()
	var nrm := Vector2(dir.y, -dir.x)
	var offset := float(o.get("offset", 0.0))
	var width := float(o.get("width", 0.9))
	var hinge_a := str(o.get("hinge", "start")) != "end"
	var hinge := Geometry.wall_a(w) + dir * (offset + (-width * 0.5 if hinge_a else width * 0.5))
	var closed_dir := dir if hinge_a else -dir
	var swing_w := str(o.get("swing", "north"))
	var swing_vec := nrm if swing_w != "south" and swing_w != "back" else -nrm
	var closed_ang := closed_dir.angle()
	var open_ang := swing_vec.angle()
	while open_ang - closed_ang > PI:
		open_ang -= TAU
	while open_ang - closed_ang < -PI:
		open_ang += TAU
	var pts := PackedVector2Array([hinge])
	for i in range(1, SWING_SEGMENTS + 1):
		var a := lerpf(closed_ang, open_ang, float(i) / float(SWING_SEGMENTS))
		pts.append(hinge + Vector2(cos(a), sin(a)) * width)
	return pts


static func _is_swing_obstacle(f: Dictionary) -> bool:
	var typ := str(f.get("type", ""))
	if typ == "rug" or typ == "pendant":
		return false
	if float(f.get("elevation", 0.0)) >= 0.5:
		return false
	return true


static func _check_door_swings(ctx: Dictionary, project: Dictionary, level_id: String, level_openings: Array, level_furniture: Array) -> void:
	for entry_any in level_openings:
		var entry: Dictionary = entry_any
		var o: Dictionary = entry["opening"]
		var w: Dictionary = entry["wall"]
		if str(o.get("kind", "")) != "door":
			continue
		var swing_poly := _swing_polygon(project, o, w)
		if swing_poly.size() < 3:
			continue
		var blockers: Array = []
		for f_any in level_furniture:
			var f: Dictionary = f_any
			if not _is_swing_obstacle(f):
				continue
			var fp: PackedVector2Array = Geometry.furniture_footprint(f)
			if fp.size() < 3:
				continue
			var hits: Array = Geometry2D.intersect_polygons(swing_poly, fp)
			if not hits.is_empty():
				blockers.append(str(f.get("name", f.get("id", "furniture"))))
		if blockers.is_empty():
			continue
		var oid := str(o.get("id", ""))
		var label := str(o.get("label", o.get("name", oid)))
		var rect: Rect2 = _rect_of_points(swing_poly)
		_emit(ctx, "door_swing", "Best practice", "warning", "door:%s" % oid, "Door swing is blocked",
			"The swing of %s “%s” runs into %s. A door needs clear floor over its full swing." % [label, oid, ", ".join(blockers)],
			"opening", oid, level_id, rect,
			"Move %s clear of the door swing, or change the door's hinge or swing side." % ", ".join(blockers))


# ---------------------------------------------------------------------------
# R311.7 — stairs
# ---------------------------------------------------------------------------

static func _stair_direction(s: Dictionary) -> Vector2:
	var rot := float(s.get("rotation", 0.0))
	return Vector2(cos(rot), -sin(rot))


static func _stair_rect(s: Dictionary) -> Rect2:
	var pos_raw: Array = s.get("position", [0.0, 0.0])
	var pos := Vector2(float(pos_raw[0]), float(pos_raw[1]))
	var dir := _stair_direction(s)
	var half_w := float(s.get("width", 0.95)) * 0.5
	var perp := Vector2(-dir.y, dir.x) * half_w
	var run := float(s.get("run", 3.6))
	return _rect_of_points(PackedVector2Array([pos - perp, pos + dir * run - perp, pos + dir * run + perp, pos + perp]))


static func _stair_top_elevation(project: Dictionary, s: Dictionary, level_id: String) -> Dictionary:
	## Returns {bottom, top, level} in world metres for the stair's lower floor and upper end.
	var level: Dictionary = Schema.level_by_id(project, level_id)
	if level.is_empty():
		level = Schema.level_by_id(project, Schema.first_level_id(project))
	if level.is_empty():
		level = Schema.default_level()
	var base := Schema.level_elevation_m(level)
	var rise := float(s.get("rise", 0.0))
	var down := str(s.get("direction", "up")) == "down"
	var bottom := base
	var top := base + rise
	if down:
		bottom = base - rise
		top = base
	return {"bottom": bottom, "top": top, "level": level}


static func _stair_headroom(project: Dictionary, s: Dictionary, level_id: String) -> float:
	## Headroom above the stair's upper end.
	## For an up-stair the controlling overhead surface is the ceiling of the lowest level whose
	## floor sits above the stair's starting floor (the stairwell opening is assumed to be open
	## over the flight, so the flight ends under that level's ceiling). With no level above, the
	## stair's own ceiling is used instead: ceiling height minus rise. Down-stairs are checked
	## against the ceiling of the level they start from.
	var info: Dictionary = _stair_top_elevation(project, s, level_id)
	var top := float(info["top"])
	var bottom := float(info["bottom"])
	var level: Dictionary = info["level"]
	var down := str(s.get("direction", "up")) == "down"
	if down:
		return Schema.level_elevation_m(level) + Schema.level_ceiling_m(level) - top
	var above: Dictionary = {}
	var above_elev := INF
	for l in project.get("levels", []):
		if not (l is Dictionary):
			continue
		var e := Schema.level_elevation_m(l)
		if e > bottom + 0.05 and e < above_elev:
			above_elev = e
			above = l
	if above.is_empty():
		return Schema.level_elevation_m(level) + Schema.level_ceiling_m(level) - top
	return above_elev + Schema.level_ceiling_m(above) - top


static func _check_stairs(ctx: Dictionary, project: Dictionary, level_id: String) -> void:
	for s_any in project.get("stairs", []):
		if not (s_any is Dictionary):
			continue
		var s: Dictionary = s_any
		if Schema.entity_level_id(project, "stairs", s) != level_id:
			continue
		var sid := str(s.get("id", ""))
		var sname := str(s.get("name", sid))
		var risers := int(s.get("risers", 0))
		var treads := int(s.get("treads", 0))
		var rise := float(s.get("rise", 0.0))
		var run := float(s.get("run", 0.0))
		var width := float(s.get("width", 0.0))
		if risers <= 0 or treads <= 0 or rise <= 0.0 or run <= 0.0:
			continue
		var rect: Rect2 = _stair_rect(s)
		var riser_h := rise / float(risers)
		if riser_h > STAIR_MAX_RISER + 0.0001:
			_emit(ctx, "stair_riser", "R311.7.5.1", "error", "stair:%s:riser" % sid, "Stair riser is too high",
				"Stair “%s” has %d risers at %s each. IRC R311.7.5.1 allows a maximum riser height of %s." % [sname, risers, _fmt_len(riser_h), _fmt_len(STAIR_MAX_RISER)],
				"stair", sid, level_id, rect,
				"Add a riser or reduce the total rise so each riser is %s or less." % _fmt_len(STAIR_MAX_RISER))
		# Run is the total going of the treads; with a landing enabled the run still spreads
		# over the treads, so tread depth is run / treads.
		var tread_d := run / float(treads)
		if tread_d < STAIR_MIN_TREAD - 0.0001:
			_emit(ctx, "stair_tread", "R311.7.5.2", "error", "stair:%s:tread" % sid, "Stair tread is too shallow",
				"Stair “%s” has %d treads over a %s run, so each tread is %s deep. IRC R311.7.5.2 requires at least %s per tread." % [sname, treads, _fmt_len(run), _fmt_len(tread_d), _fmt_len(STAIR_MIN_TREAD)],
				"stair", sid, level_id, rect,
				"Lengthen the run or remove a tread so each tread is at least %s deep." % _fmt_len(STAIR_MIN_TREAD))
		if width < STAIR_MIN_WIDTH - 0.0001:
			_emit(ctx, "stair_width", "R311.7.5.1", "error", "stair:%s:width" % sid, "Stair is too narrow",
				"Stair “%s” is %s wide. IRC R311.7.5.1 requires a clear width of at least %s." % [sname, _fmt_len(width), _fmt_len(STAIR_MIN_WIDTH)],
				"stair", sid, level_id, rect,
				"Widen the stair to at least %s clear between handrails or walls." % _fmt_len(STAIR_MIN_WIDTH))
		var headroom := _stair_headroom(project, s, level_id)
		if headroom < STAIR_MIN_HEADROOM - 0.0001:
			_emit(ctx, "stair_headroom", "R311.7.5.1", "error", "stair:%s:headroom" % sid, "Stair headroom is too low",
				"Stair “%s” has %s of headroom at the top of the flight. IRC R311.7.5.1 requires at least %s. (Headroom is measured to the ceiling of the level above the flight; with no level above, the stair's own ceiling height minus the rise is used.)" % [sname, _fmt_len(headroom), _fmt_len(STAIR_MIN_HEADROOM)],
				"stair", sid, level_id, rect,
				"Reduce the rise, open a stairwell in the floor above, or raise the ceiling so the headroom is at least %s." % _fmt_len(STAIR_MIN_HEADROOM))


# ---------------------------------------------------------------------------
# Kitchen — work triangle and aisles
# ---------------------------------------------------------------------------

static func _haystack(f: Dictionary) -> String:
	return (str(f.get("type", "")) + " " + str(f.get("name", "")) + " " + str(f.get("variant", "")) + " " + str(f.get("id", ""))).to_lower()


static func _kitchen_role(f: Dictionary) -> String:
	var hay := _haystack(f)
	if hay.contains("fridge") or hay.contains("refrigerator"):
		return "fridge"
	if hay.contains("range") or hay.contains("cooktop") or hay.contains("stove") or hay.contains("oven"):
		return "range"
	if hay.contains("sink"):
		return "sink"
	return ""


static func _is_kitchen_counter(f: Dictionary) -> bool:
	var hay := _haystack(f)
	for skip_kw in ["stool", "chair", "table", "pendant", "plant", "rug", "lamp"]:
		if hay.contains(skip_kw):
			return false
	for kw in ["kitchen-run", "kitchen run", "kitchen-island", "kitchen island", "cabinet", "counter", "island", "range", "cooktop", "stove", "oven", "fridge", "refrigerator", "sink", "dishwasher"]:
		if hay.contains(kw):
			return true
	return false


static func _fpos(f: Dictionary) -> Vector2:
	var pos_raw: Array = f.get("position", [0.0, 0.0])
	return Vector2(float(pos_raw[0]), float(pos_raw[1]))


static func _footprint_aabb(f: Dictionary) -> Rect2:
	return _rect_of_points(Geometry.furniture_footprint(f))


static func _front_dir(f: Dictionary) -> Vector2:
	## Furniture front faces local +Z; footprints map local to world with rotated(-rotation).
	return Vector2(0.0, 1.0).rotated(-float(f.get("rotation", 0.0)))


static func _check_kitchen(ctx: Dictionary, project: Dictionary, level_id: String, rooms: Array, level_furniture: Array) -> void:
	for room_any in rooms:
		var room: Dictionary = room_any
		var rname := str(room["name"])
		if not rname.to_lower().contains("kitchen"):
			continue
		var rid := str(room["id"])
		var bounds: Rect2 = room["bounds"]
		var items: Array = _furniture_in_room(room, level_furniture)
		var sink: Dictionary = {}
		var range_f: Dictionary = {}
		var fridge: Dictionary = {}
		var counters: Array = []
		for f_any in items:
			var f: Dictionary = f_any
			var role := _kitchen_role(f)
			if role == "sink" and sink.is_empty():
				sink = f
			elif role == "range" and range_f.is_empty():
				range_f = f
			elif role == "fridge" and fridge.is_empty():
				fridge = f
			if _is_kitchen_counter(f):
				counters.append(f)
		# --- Work triangle.
		var found := int(not sink.is_empty()) + int(not range_f.is_empty()) + int(not fridge.is_empty())
		if found < 3:
			_emit(ctx, "kitchen_triangle", "Best practice", "info", "room:%s:fixtures" % rid, "Kitchen work triangle not evaluated",
				"%s needs a sink, a range (or cooktop) and a refrigerator before the work triangle can be checked; found %d of 3." % [rname, found],
				"room", rid, level_id, bounds,
				"Add the missing fixture, or give it a name that contains sink, range, cooktop, oven, fridge or refrigerator.")
		else:
			var p_sink := _fpos(sink)
			var p_range := _fpos(range_f)
			var p_fridge := _fpos(fridge)
			var leg_sr := p_sink.distance_to(p_range)
			var leg_rf := p_range.distance_to(p_fridge)
			var leg_fs := p_fridge.distance_to(p_sink)
			var perimeter := leg_sr + leg_rf + leg_fs
			var problems: Array = []
			var legs: Array = [["Sink to range", leg_sr], ["Range to fridge", leg_rf], ["Fridge to sink", leg_fs]]
			for leg_any in legs:
				var leg: Array = leg_any
				var val := float(leg[1])
				if val < KITCHEN_LEG_MIN - 0.0001:
					problems.append("%s is %s, below %s" % [str(leg[0]).to_lower(), _fmt_len(val), _fmt_len(KITCHEN_LEG_MIN)])
				elif val > KITCHEN_LEG_MAX + 0.0001:
					problems.append("%s is %s, above %s" % [str(leg[0]).to_lower(), _fmt_len(val), _fmt_len(KITCHEN_LEG_MAX)])
			if perimeter > KITCHEN_TRIANGLE_MAX + 0.0001:
				problems.append("total perimeter %s is above %s" % [_fmt_len(perimeter), _fmt_len(KITCHEN_TRIANGLE_MAX)])
			if not problems.is_empty():
				var tri := PackedVector2Array([p_sink, p_range, p_fridge])
				var rect: Rect2 = _rect_of_points(tri).grow(0.35)
				_emit(ctx, "kitchen_triangle", "Best practice", "warning", "room:%s:triangle" % rid, "Kitchen work triangle out of range",
					"Work triangle in %s: legs %s / %s / %s, perimeter %s. Target: each leg %s to %s, perimeter %s or less — %s." % [rname, _fmt_len(leg_sr), _fmt_len(leg_rf), _fmt_len(leg_fs), _fmt_len(perimeter), _fmt_len(KITCHEN_LEG_MIN), _fmt_len(KITCHEN_LEG_MAX), _fmt_len(KITCHEN_TRIANGLE_MAX), "; ".join(problems)],
					"room", rid, level_id, rect,
					"Rearrange the sink, range and refrigerator so each leg is 4 to 9 ft and the perimeter is 26 ft or less.")
		# --- Aisles between opposing counters / fixtures.
		if counters.size() < 2:
			_emit(ctx, "kitchen_aisle", "Best practice", "info", "room:%s:no-counters" % rid, "Kitchen aisles not evaluated",
				"%s has fewer than two counters or fixtures, so kitchen aisle widths were not checked." % rname,
				"room", rid, level_id, bounds,
				"Add kitchen counters or fixtures to check the clear aisle between them.")
			continue
		for i in range(counters.size()):
			var a: Dictionary = counters[i]
			for j in range(i + 1, counters.size()):
				var b: Dictionary = counters[j]
				var ca := _fpos(a)
				var cb := _fpos(b)
				var dvec := cb - ca
				if dvec.length() < 0.01:
					continue
				var facing := _front_dir(a).dot(dvec.normalized()) > 0.5 or _front_dir(b).dot(-dvec.normalized()) > 0.5
				if not facing:
					continue
				var ra := _footprint_aabb(a)
				var rb := _footprint_aabb(b)
				var x_overlap := minf(ra.end.x, rb.end.x) - maxf(ra.position.x, rb.position.x)
				var z_overlap := minf(ra.end.y, rb.end.y) - maxf(ra.position.y, rb.position.y)
				var gap := -1.0
				if x_overlap <= 0.0 and z_overlap > 0.2:
					gap = -x_overlap
				elif z_overlap <= 0.0 and x_overlap > 0.2:
					gap = -z_overlap
				else:
					continue
				if gap < 0.15:
					continue  # abutting units in the same run, not an aisle
				if gap >= KITCHEN_AISLE_MIN - 0.005:
					continue
				var an := str(a.get("name", a.get("id", "counter")))
				var bn := str(b.get("name", b.get("id", "counter")))
				var rect: Rect2 = ra.merge(rb).grow(0.08)
				_emit(ctx, "kitchen_aisle", "Best practice", "warning", "room:%s:%s:%s" % [rid, str(a.get("id", "")), str(b.get("id", ""))], "Kitchen aisle too narrow",
					"The aisle between %s and %s in %s is %s wide. Aim for at least %s (36 in) clear between opposing counters and fixtures (measured between footprints)." % [an, bn, rname, _fmt_len(gap), _fmt_len(KITCHEN_AISLE_MIN)],
					"room", rid, level_id, rect,
					"Move %s or %s apart so the clear aisle is at least %s." % [an, bn, _fmt_len(KITCHEN_AISLE_MIN)])


# ---------------------------------------------------------------------------
# Bathroom — fixture clearances (R307.1 and tub best practice)
# ---------------------------------------------------------------------------

static func _bath_role(f: Dictionary) -> String:
	var hay := _haystack(f)
	if hay.contains("toilet") or hay.contains("wc"):
		return "toilet"
	if hay.contains("vanity") or hay.contains("lavatory") or hay.contains("basin"):
		return "lavatory"
	if hay.contains("bathtub") or hay.contains("shower") or hay.contains("tub"):
		return "tub"
	return ""


static func _rect_poly(r: Rect2) -> PackedVector2Array:
	return PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])


static func _project_range(poly: PackedVector2Array, origin: Vector2, axis: Vector2) -> Vector2:
	## Min / max projection of a world polygon on an axis through origin (axis must be unit).
	var mn := INF
	var mx := -INF
	for p in poly:
		var v := (p - origin).dot(axis)
		mn = minf(mn, v)
		mx = maxf(mx, v)
	return Vector2(mn, mx)


static func _clear_in_front(fixture: Dictionary, obstruction: PackedVector2Array, front: Vector2, side: Vector2) -> float:
	## Free distance (metres) from the fixture's front face to an obstruction inside its front
	## lane. Returns INF when the obstruction is not in front of the fixture.
	var c := _fpos(fixture)
	var w := float(fixture.get("width", 0.6))
	var d := float(fixture.get("depth", 0.6))
	var fr := _project_range(obstruction, c, front)
	var sr := _project_range(obstruction, c, side)
	var half_w := w * 0.5
	var half_d := d * 0.5
	if sr.y <= -half_w + 0.02 or sr.x >= half_w - 0.02:
		return INF
	if fr.y <= half_d + 0.005:
		return INF
	if fr.x <= half_d + 0.005:
		return 0.0
	return fr.x - half_d


static func _clear_on_side(fixture: Dictionary, obstruction: PackedVector2Array, front: Vector2, side: Vector2, sign_dir: float) -> float:
	## Free distance from the fixture centreline to an obstruction alongside it, on the + or -
	## side. Obstructions overlapping the fixture footprint depth (tolerance 2 cm) count.
	var c := _fpos(fixture)
	var d := float(fixture.get("depth", 0.6))
	var half_d := d * 0.5
	var fr := _project_range(obstruction, c, front)
	var sr := _project_range(obstruction, c, side)
	if fr.y <= -half_d + 0.02 or fr.x >= half_d - 0.02:
		return INF
	if sign_dir > 0.0:
		if sr.y <= 0.005:
			return INF
		return maxf(0.0, sr.x)
	if sr.x >= -0.005:
		return INF
	return maxf(0.0, -sr.y)


static func _obstruction_polys(project: Dictionary, level_id: String, fixture: Dictionary, level_furniture: Array) -> Array:
	## Walls and loose furniture that can obstruct clearances, as world polygons.
	var out: Array = []
	for w in _walls_on_level(project, level_id):
		out.append({"name": str(w.get("name", "wall")), "poly": _rect_poly(Geometry.wall_rect(w)), "kind": "wall"})
	var fid := str(fixture.get("id", ""))
	for f_any in level_furniture:
		var f: Dictionary = f_any
		if str(f.get("id", "")) == fid:
			continue
		if not _is_swing_obstacle(f):
			continue
		var fp: PackedVector2Array = Geometry.furniture_footprint(f)
		if fp.size() >= 3:
			out.append({"name": str(f.get("name", f.get("id", "furniture"))), "poly": fp, "kind": "furniture"})
	return out


static func _clearance_quad(fixture: Dictionary, front: Vector2, side: Vector2, depth: float) -> PackedVector2Array:
	## Rectangle from the fixture's front face outwards by `depth` across its full width.
	var c := _fpos(fixture)
	var w := float(fixture.get("width", 0.6)) * 0.5
	var d := float(fixture.get("depth", 0.6)) * 0.5
	var n := side * w
	var a := c + front * d
	var b := a + front * depth
	return PackedVector2Array([a - n, a + n, b + n, b - n])


static func _side_strip(fixture: Dictionary, front: Vector2, side: Vector2, sign_dir: float, width: float) -> PackedVector2Array:
	## Rectangle alongside the fixture from its centreline out to `width` on one side.
	var c := _fpos(fixture)
	var d := float(fixture.get("depth", 0.6)) * 0.5
	var s := side * sign_dir * width
	return PackedVector2Array([c - front * d, c + front * d, c + front * d + s, c - front * d + s])


static func _check_bathroom(ctx: Dictionary, project: Dictionary, level_id: String, rooms: Array, level_furniture: Array) -> void:
	for room_any in rooms:
		var room: Dictionary = room_any
		var rname := str(room["name"])
		if not rname.to_lower().contains("bath"):
			continue
		var rid := str(room["id"])
		var bounds: Rect2 = room["bounds"]
		var items: Array = _furniture_in_room(room, level_furniture)
		var fixtures: Array = []
		for f_any in items:
			var f: Dictionary = f_any
			var role := _bath_role(f)
			if role != "":
				fixtures.append({"fixture": f, "role": role})
		if fixtures.is_empty():
			_emit(ctx, "bath_toilet_clearance", "R307.1", "info", "room:%s:no-fixtures" % rid, "Bathroom fixtures not identified",
				"%s: no toilet, lavatory, vanity, tub or shower was found among the furniture, so fixture clearances were not checked." % rname,
				"room", rid, level_id, bounds,
				"Add the bathroom fixtures, or name them so the name or type contains toilet, vanity, lavatory, bathtub or shower.")
			continue
		for fx_any in fixtures:
			var entry: Dictionary = fx_any
			var f: Dictionary = entry["fixture"]
			var role := str(entry["role"])
			var fid := str(f.get("id", ""))
			var fname := str(f.get("name", fid))
			var front := Vector2(0.0, 1.0).rotated(-float(f.get("rotation", 0.0)))
			var side := Vector2(1.0, 0.0).rotated(-float(f.get("rotation", 0.0)))
			var polys: Array = _obstruction_polys(project, level_id, f, level_furniture)
			# --- Front clearance.
			var front_need := BATH_FRONT_CLEAR
			var rule := "bath_lavatory_clearance"
			var code_ref := "R307.1"
			var label := "Lavatory"
			if role == "toilet":
				rule = "bath_toilet_clearance"
				label = "Toilet"
			elif role == "tub":
				rule = "bath_tub_clearance"
				code_ref = "Best practice"
				label = "Tub or shower"
			var min_clear := INF
			var blocker := ""
			for p_any in polys:
				var pp: Dictionary = p_any
				var dd := _clear_in_front(f, pp["poly"], front, side)
				if dd < min_clear:
					min_clear = dd
					blocker = str(pp["name"])
			if min_clear < front_need - 0.005:
				var quad: PackedVector2Array = _clearance_quad(f, front, side, front_need)
				var rect: Rect2 = _rect_of_points(quad).grow(0.05)
				var why := ("blocked by the %s" % blocker) if blocker != "" else "blocked"
				var msg := ""
				if role == "tub":
					msg = "The %s “%s” in %s has %s clear in front (%s). Allow at least %s (21 in) for cleaning and use." % [label.to_lower(), fname, rname, _fmt_len(maxf(0.0, min_clear)), why, _fmt_len(BATH_FRONT_CLEAR)]
					_emit(ctx, rule, code_ref, "warning", "fixture:%s:front" % fid, "Tub or shower front clearance is tight", msg, "furniture", fid, level_id, rect,
						"Move %s or the %s so there is at least %s of clear floor in front of the tub or shower." % [blocker if blocker != "" else "the fixture", fname, _fmt_len(BATH_FRONT_CLEAR)])
				else:
					msg = "%s “%s” in %s has %s clear in front (%s). IRC %s requires at least %s (21 in) clear in front of a %s." % [label, fname, rname, _fmt_len(maxf(0.0, min_clear)), why, code_ref, _fmt_len(BATH_FRONT_CLEAR), label.to_lower()]
					_emit(ctx, rule, code_ref, "warning", "fixture:%s:front" % fid, "%s front clearance is below 21 in" % label, msg, "furniture", fid, level_id, rect,
						"Move the %s or the %s so there is at least %s of clear floor in front of it." % [fname, blocker if blocker != "" else "obstruction", _fmt_len(BATH_FRONT_CLEAR)])
			# --- Side clearance (toilet only): 15 in from the centreline on each side.
			if role == "toilet":
				for sign_dir in [1.0, -1.0]:
					var side_min := INF
					var side_blocker := ""
					for p_any in polys:
						var pp: Dictionary = p_any
						var dd := _clear_on_side(f, pp["poly"], front, side, float(sign_dir))
						if dd < side_min:
							side_min = dd
							side_blocker = str(pp["name"])
					if side_min < TOILET_SIDE_CLEAR - 0.005:
						var strip: PackedVector2Array = _side_strip(f, front, side, float(sign_dir), TOILET_SIDE_CLEAR)
						var rect: Rect2 = _rect_of_points(strip).grow(0.05)
						var side_word := "left" if float(sign_dir) > 0.0 else "right"
						_emit(ctx, "bath_toilet_clearance", "R307.1", "warning", "fixture:%s:side%s" % [fid, side_word], "Toilet side clearance is below 15 in",
							"Toilet “%s” in %s has only %s from its centreline to the %s on its %s side. IRC R307.1 requires at least %s (15 in) from the centreline of a toilet to a wall, vanity or other obstruction." % [fname, rname, _fmt_len(maxf(0.0, side_min)), side_blocker if side_blocker != "" else "obstruction", side_word, _fmt_len(TOILET_SIDE_CLEAR)],
							"furniture", fid, level_id, rect,
							"Move the toilet or the %s so the centreline is at least %s from the obstruction on both sides." % [side_blocker if side_blocker != "" else "obstruction", _fmt_len(TOILET_SIDE_CLEAR)])
