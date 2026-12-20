extends RefCounted
class_name HWStairSolver
## Parametric stair solver for straight, L-shaped, U-shaped and winder stairs (Phase 3A).
##
## Conventions (all plan lengths in metres, heights in metres above the stair's level floor):
##  - Plan coordinates are Vector2(x, z). `position` [x, z] is the start of the first riser on
##    the centre line of the first flight.
##  - `rotation` (radians) sets the travel direction of the first flight:
##      dir = (cos rot, -sin rot), right = (sin rot, cos rot)
##    Local (u, v) maps to plan `position + dir * u + right * v * turn`.
##  - `turn` (default +1) is +1 for a right-hand turn and -1 for a left-hand turn (L, U, winder).
##  - `run` is the total going over the treads (sum of flight runs). `rise` is the total rise.
##    Tread depth d = run / treads. Effective riser count:
##      straight, winder:  treads + 1
##      l-shaped, u-shaped: treads + 2 (the landing is a step, not a tread)
##    Riser height r = rise / n_risers. The record's `risers` field is informational; the solver
##    derives the structural count from kind and treads.
##  - L-shaped: flight 1 along +u, then a landing of depth `landing.depth` (default = width),
##    then flight 2 travels along +v (right turn) from the far side of the landing.
##  - U-shaped: flight 1 along +u, landing across both flights (depth `landing.depth`,
##    width 2*width + well), then flight 2 travels along -u, offset by width + well.width
##    (the well is used when `well.enabled`).
##  - Winder: flight 1 along +u, then a square corner (width x width) holding 3 winder treads
##    (or fewer when treads < 3) fanning around the inside corner, then flight 2 along +v.
##    `run` stays the nominal going over the treads; the corner adds one stair width to the
##    footprint along the first flight.
##  - `direction` "up": local y runs from 0 at the bottom to `rise` at the top.
##    "down": the same geometry shifted down by `rise`; the walk path runs from this floor
##    (y = 0) down to y = -rise.
##  - Stairwell: for up stairs the opening in the floor above covers every tread/landing whose
##    top is higher than rise - 2.032 m (6 ft 8 in headroom). For down stairs it covers the
##    whole stair footprint. `stairwell_rects` holds one plan-aligned bounding rectangle per
##    connected opening group (currently at most one); `stairwell_polygons` holds the exact
##    plan polygons.
##  - Output coordinates: Vector3(plan x, local y, plan z); polygons are plan Vector2(x, z).

const KINDS := ["straight", "l-shaped", "u-shaped", "winder"]
const HEADROOM_M := 2.032
const IRC_MAX_RISER_M := 0.19685
const IRC_MIN_TREAD_M := 0.254
const IRC_MIN_WIDTH_M := 0.9144
const WINDER_TREADS := 3
const HANDRAIL_HEIGHT := 0.9
const DEFAULT_RUN := 3.6
const DEFAULT_TREADS := 14
const DEFAULT_TREAD_DEPTH := 0.2571


class Frame:
	extends RefCounted
	var origin: Vector2 = Vector2.ZERO
	var dir: Vector2 = Vector2.RIGHT
	var right: Vector2 = Vector2.DOWN
	var mirror: int = 1

	func plan(u: float, v: float) -> Vector2:
		return origin + dir * u + right * (v * float(mirror))

	func pt(u: float, v: float, y: float) -> Vector3:
		var p: Vector2 = plan(u, v)
		return Vector3(p.x, y, p.y)

	func poly(uv: PackedVector2Array) -> PackedVector2Array:
		var out := PackedVector2Array()
		for q in uv:
			out.append(plan(q.x, q.y))
		return out

	func pts(uv: PackedVector2Array, y: float) -> PackedVector3Array:
		var out := PackedVector3Array()
		for q in uv:
			out.append(pt(q.x, q.y, y))
		return out


static func is_supported_kind(kind: String) -> bool:
	return _norm_kind(kind) != ""


static func _norm_kind(kind: String) -> String:
	match kind.strip_edges().to_lower():
		"straight":
			return "straight"
		"l-shaped", "l", "l-shape":
			return "l-shaped"
		"u-shaped", "u", "u-shape":
			return "u-shaped"
		"winder", "winders":
			return "winder"
	return ""


static func _num(value: Variant, fallback: float) -> float:
	if value is float or value is int:
		return float(value)
	return fallback


static func _vec2(value: Variant, fallback: Vector2) -> Vector2:
	if value is Array and (value as Array).size() >= 2:
		return Vector2(_num(value[0], fallback.x), _num(value[1], fallback.y))
	return fallback


static func _frac(value: float, fallback: float) -> float:
	if is_nan(value) or is_inf(value):
		return fallback
	return value


static func default_record(kind: String, id: String, level_id: String, position: Vector2, rotation: float, opts: Dictionary = {}) -> Dictionary:
	## Builds a stair record that meets the IRC stair limits: riser <= 7.75 in, tread >= 10 in,
	## width >= 36 in. opts: rise (m), width (m), run (m), treads (int), direction ("up"|"down"),
	## handrails (bool), stringers (int), turn (1|-1), name (String).
	var k: String = _norm_kind(kind)
	if k == "":
		k = "straight"
	var is_el: bool = k == "l-shaped" or k == "u-shaped"
	var rise: float = maxf(_num(opts.get("rise", 2.7), 2.7), 0.3)
	var width: float = maxf(_num(opts.get("width", 1.0), 1.0), IRC_MIN_WIDTH_M)
	var treads: int = maxi(2 if is_el else 1, int(round(_num(opts.get("treads", DEFAULT_TREADS), float(DEFAULT_TREADS)))))
	var extra: int = 2 if is_el else 1
	var n_risers: int = treads + extra
	while rise / float(n_risers) > IRC_MAX_RISER_M - 0.00001:
		treads += 1
		n_risers = treads + extra
	var min_run: float = float(treads) * (IRC_MIN_TREAD_M + 0.003)
	var run: float = maxf(_num(opts.get("run", float(treads) * DEFAULT_TREAD_DEPTH), float(treads) * DEFAULT_TREAD_DEPTH), min_run)
	var direction: String = str(opts.get("direction", "up"))
	if not ["up", "down"].has(direction):
		direction = "up"
	var landing_depth: float = width
	if k == "u-shaped":
		landing_depth = width
	return {
		"id": id,
		"name": str(opts.get("name", "Stair")),
		"entityType": "Stair",
		"levelId": level_id,
		"kind": k,
		"position": [snappedf(position.x, 0.0001), snappedf(position.y, 0.0001)],
		"rotation": snappedf(rotation, 0.0001),
		"width": snappedf(width, 0.0001),
		"run": snappedf(run, 0.001),
		"rise": snappedf(rise, 0.001),
		"risers": n_risers,
		"treads": treads,
		"tread_depth": snappedf(run / float(treads), 0.0001),
		"rise_height": snappedf(rise / float(n_risers), 0.0001),
		"direction": direction,
		"landing": {"enabled": is_el, "width": snappedf(width, 0.0001), "depth": snappedf(landing_depth, 0.0001)},
		"well": {"enabled": k == "u-shaped", "width": 0.0},
		"handrails": bool(opts.get("handrails", true)),
		"stringers": clampi(int(round(_num(opts.get("stringers", 2), 2.0))), 1, 4),
		"turn": -1 if _num(opts.get("turn", 1.0), 1.0) < 0.0 else 1,
	}


static func solve(stair: Dictionary) -> Dictionary:
	## Solves one stair record. Always returns a dictionary with ok/errors; on ok=false some
	## arrays may be empty. See the file header for the meaning of every key.
	var errors: Array[String] = []
	var raw_kind: String = str(stair.get("kind", "straight"))
	var kind: String = _norm_kind(raw_kind)
	if kind == "":
		errors.append("Unknown stair kind “%s”. Use straight, l-shaped, u-shaped or winder." % raw_kind)
		kind = "straight"
	var pos: Vector2 = _vec2(stair.get("position", null), Vector2.ZERO)
	var rot: float = _num(stair.get("rotation", 0.0), 0.0)
	var width: float = _num(stair.get("width", 1.0), 1.0)
	var rise: float = _num(stair.get("rise", 2.7), 2.7)
	var run: float = _num(stair.get("run", DEFAULT_RUN), DEFAULT_RUN)
	var treads: int = int(round(_num(stair.get("treads", float(DEFAULT_TREADS)), float(DEFAULT_TREADS))))
	if width <= 0.1:
		errors.append("Stair width must be positive.")
		width = 1.0
	if rise <= 0.05:
		errors.append("Stair rise must be positive.")
		rise = 2.7
	if run <= 0.05:
		errors.append("Stair run must be positive.")
		run = DEFAULT_RUN
	if treads < 1:
		errors.append("A stair needs at least one tread.")
		treads = DEFAULT_TREADS
	var direction: String = str(stair.get("direction", "up"))
	if not ["up", "down"].has(direction):
		direction = "up"
	var stringers: int = clampi(int(round(_num(stair.get("stringers", 2), 2.0))), 1, 4)
	var handrails: bool = bool(stair.get("handrails", true))
	var mirror: int = -1 if _num(stair.get("turn", 1.0), 1.0) < 0.0 else 1
	var landing: Dictionary = stair.get("landing", {}) if (stair.get("landing", {}) is Dictionary) else {}
	var well: Dictionary = stair.get("well", {}) if (stair.get("well", {}) is Dictionary) else {}
	var is_el: bool = kind == "l-shaped" or kind == "u-shaped"
	var landing_depth: float = _frac(_num(landing.get("depth", width), width), width)
	if not bool(landing.get("enabled", is_el)) or landing_depth <= 0.05:
		landing_depth = width
	landing_depth = clampf(landing_depth, 0.5, 4.0)
	var gap: float = 0.0
	if bool(well.get("enabled", false)):
		gap = clampf(_num(well.get("width", 0.0), 0.0), 0.0, 2.0)
	var n_risers: int = treads + (2 if is_el else 1)
	var r: float = rise / float(n_risers)
	var d: float = run / float(treads)
	var frame := Frame.new()
	frame.origin = pos
	frame.dir = Vector2(cos(rot), -sin(rot))
	frame.right = Vector2(sin(rot), cos(rot))
	frame.mirror = mirror

	var surfaces: Array = []  # {type, uv, z, flight, fa, fb, ba, bb}
	var flights: Array = []   # {s, e, side, y0, y1}
	var walk_uv: Array = []   # [u, v, y_up] points, bottom to top
	var hw: float = width * 0.5

	if kind == "straight":
		for i in treads:
			var u0: float = float(i) * d
			var u1: float = float(i + 1) * d
			surfaces.append(_surface("tread", _rect_uv(u0, u1, -hw, hw), float(i + 1) * r, 0, Vector2(u0, -hw), Vector2(u0, hw), Vector2(u1, -hw), Vector2(u1, hw)))
		flights.append({"s": Vector2.ZERO, "e": Vector2(run, 0.0), "side": Vector2(0.0, 1.0), "y0": 0.0, "y1": rise})
		walk_uv = [[0.0, 0.0, 0.0], [run, 0.0, rise]]

	elif kind == "l-shaped":
		var f1: int = (treads + 1) / 2
		var f2: int = treads - f1
		var run1: float = float(f1) * d
		var run2: float = float(f2) * d
		var land_z: float = float(f1 + 1) * r
		for i in f1:
			var u0b: float = float(i) * d
			var u1b: float = float(i + 1) * d
			surfaces.append(_surface("tread", _rect_uv(u0b, u1b, -hw, hw), float(i + 1) * r, 0, Vector2(u0b, -hw), Vector2(u0b, hw), Vector2(u1b, -hw), Vector2(u1b, hw)))
		surfaces.append(_surface("landing", _rect_uv(run1, run1 + landing_depth, -hw, hw), land_z, 0, Vector2(run1, -hw), Vector2(run1, hw), Vector2(run1 + landing_depth, -hw), Vector2(run1 + landing_depth, hw)))
		var u_c: float = run1 + landing_depth - hw
		for j in f2:
			var v0: float = hw + float(j) * d
			var v1: float = hw + float(j + 1) * d
			surfaces.append(_surface("tread", _rect_uv(u_c - hw, u_c + hw, v0, v1), float(f1 + 2 + j) * r, 1, Vector2(u_c - hw, v0), Vector2(u_c + hw, v0), Vector2(u_c - hw, v1), Vector2(u_c + hw, v1)))
		flights.append({"s": Vector2.ZERO, "e": Vector2(run1, 0.0), "side": Vector2(0.0, 1.0), "y0": 0.0, "y1": land_z})
		flights.append({"s": Vector2(u_c, hw), "e": Vector2(u_c, hw + run2), "side": Vector2(1.0, 0.0), "y0": land_z, "y1": rise})
		walk_uv = [[0.0, 0.0, 0.0], [run1, 0.0, land_z], [u_c, hw, land_z], [u_c, hw + run2, rise]]

	elif kind == "u-shaped":
		var f1u: int = (treads + 1) / 2
		var f2u: int = treads - f1u
		var run1u: float = float(f1u) * d
		var run2u: float = float(f2u) * d
		var land_zu: float = float(f1u + 1) * r
		for i in f1u:
			var u0c: float = float(i) * d
			var u1c: float = float(i + 1) * d
			surfaces.append(_surface("tread", _rect_uv(u0c, u1c, -hw, hw), float(i + 1) * r, 0, Vector2(u0c, -hw), Vector2(u0c, hw), Vector2(u1c, -hw), Vector2(u1c, hw)))
		var far_v: float = hw + gap + width
		surfaces.append(_surface("landing", _rect_uv(run1u, run1u + landing_depth, -hw, far_v), land_zu, 0, Vector2(run1u, -hw), Vector2(run1u, hw), Vector2(run1u + landing_depth, -hw), Vector2(run1u + landing_depth, far_v)))
		var v_c: float = hw + gap + hw
		var v_base: float = hw + gap
		for j in f2u:
			var v0u: float = v_base + float(j) * d
			var v1u: float = v_base + float(j + 1) * d
			surfaces.append(_surface("tread", _rect_uv(run1u - run2u, run1u, v0u, v1u), float(f1u + 2 + j) * r, 1, Vector2(run1u - run2u, v0u), Vector2(run1u, v0u), Vector2(run1u - run2u, v1u), Vector2(run1u, v1u)))
		flights.append({"s": Vector2.ZERO, "e": Vector2(run1u, 0.0), "side": Vector2(0.0, 1.0), "y0": 0.0, "y1": land_zu})
		flights.append({"s": Vector2(run1u, v_c), "e": Vector2(run1u - run2u, v_c), "side": Vector2(0.0, 1.0), "y0": land_zu, "y1": rise})
		walk_uv = [[0.0, 0.0, 0.0], [run1u, 0.0, land_zu], [run1u, v_c, land_zu], [run1u - run2u, v_c, rise]]

	elif kind == "winder":
		var wc: int = mini(WINDER_TREADS, treads)
		var b: int = (treads - wc) / 2
		var a: int = treads - wc - b
		var run1w: float = float(b) * d
		var run2w: float = float(a) * d
		for i in b:
			var u0w: float = float(i) * d
			var u1w: float = float(i + 1) * d
			surfaces.append(_surface("tread", _rect_uv(u0w, u1w, -hw, hw), float(i + 1) * r, 0, Vector2(u0w, -hw), Vector2(u0w, hw), Vector2(u1w, -hw), Vector2(u1w, hw)))
		var pivot := Vector2(run1w, hw)
		for k in wc:
			var th0: float = -PI * 0.5 + (PI * 0.5) * float(k) / float(wc)
			var th1: float = -PI * 0.5 + (PI * 0.5) * float(k + 1) / float(wc)
			var a0: Vector2 = _winder_ray_point(pivot, width, th0)
			var a1: Vector2 = _winder_ray_point(pivot, width, th1)
			var wedge := PackedVector2Array([pivot, a0, a1])
			surfaces.append(_surface("winder", wedge, float(b + k + 1) * r, 0, pivot, a0, pivot, a1))
		var u_cw: float = run1w + hw
		for j in a:
			var v0w: float = hw + float(j) * d
			var v1w: float = hw + float(j + 1) * d
			surfaces.append(_surface("tread", _rect_uv(run1w, run1w + width, v0w, v1w), float(b + wc + 1 + j) * r, 1, Vector2(run1w, v0w), Vector2(run1w + width, v0w), Vector2(run1w, v1w), Vector2(run1w + width, v1w)))
		var corner_z: float = float(b) * r
		flights.append({"s": Vector2.ZERO, "e": Vector2(run1w, 0.0), "side": Vector2(0.0, 1.0), "y0": 0.0, "y1": corner_z})
		var post_z: float = float(b + wc) * r
		flights.append({"s": Vector2(u_cw, hw), "e": Vector2(u_cw, hw + run2w), "side": Vector2(1.0, 0.0), "y0": post_z, "y1": rise})
		walk_uv = [[0.0, 0.0, 0.0], [run1w, 0.0, corner_z]]
		for t in range(1, 4):
			var th: float = -PI * 0.5 + (PI * 0.5) * float(t) / 4.0
			var wp := pivot + Vector2(cos(th), sin(th)) * hw
			walk_uv.append([wp.x, wp.y, float(b) * r + float(wc) * r * float(t) / 4.0])
		walk_uv.append([u_cw, hw, post_z])
		walk_uv.append([u_cw, hw + run2w, rise])

	var shift: float = -rise if direction == "down" else 0.0

	# --- Treads, landings and risers.
	var treads_out: Array = []
	var landings_out: Array = []
	var risers_out: Array = []
	var t_index: int = 0
	var r_index: int = 0
	for s_v in surfaces:
		var s: Dictionary = s_v
		var z_out: float = float(s["z"]) + shift
		var corners: PackedVector3Array = frame.pts(s["uv"], z_out)
		if str(s["type"]) == "landing":
			landings_out.append({"corners": corners, "z": snappedf(z_out, 0.0001)})
		else:
			treads_out.append({
				"index": t_index,
				"corners": corners,
				"z": snappedf(z_out, 0.0001),
				"winder": str(s["type"]) == "winder",
				"flight": int(s["flight"]),
			})
			t_index += 1
		var sb: float = z_out - r
		var fa: Vector2 = s["fa"]
		var fb: Vector2 = s["fb"]
		risers_out.append({
			"index": r_index,
			"a": frame.pt(fa.x, fa.y, sb),
			"b": frame.pt(fb.x, fb.y, sb),
			"height": snappedf(r, 0.0001),
			"z_bottom": snappedf(sb, 0.0001),
		})
		r_index += 1
	if not surfaces.is_empty():
		var top: Dictionary = surfaces[surfaces.size() - 1]
		var top_z: float = float(top["z"]) + shift
		var ba: Vector2 = top["ba"]
		var bb: Vector2 = top["bb"]
		risers_out.append({
			"index": r_index,
			"a": frame.pt(ba.x, ba.y, top_z),
			"b": frame.pt(bb.x, bb.y, top_z),
			"height": snappedf(r, 0.0001),
			"z_bottom": snappedf(top_z, 0.0001),
		})

	# --- Footprints, stairwell opening, bounds.
	var footprints: Array = []
	var hole_polys: Array = []
	var bmin := Vector2(INF, INF)
	var bmax := Vector2(-INF, -INF)
	for s_v in surfaces:
		var s: Dictionary = s_v
		var poly: PackedVector2Array = frame.poly(s["uv"])
		footprints.append(poly)
		for p in poly:
			bmin = Vector2(minf(bmin.x, p.x), minf(bmin.y, p.y))
			bmax = Vector2(maxf(bmax.x, p.x), maxf(bmax.y, p.y))
		if direction == "up":
			if float(s["z"]) > rise - HEADROOM_M + 0.0001:
				hole_polys.append(poly)
		else:
			hole_polys.append(poly)
	var stairwell_rects: Array = []
	if not hole_polys.is_empty() and bmin.x < INF:
		var hmin := Vector2(INF, INF)
		var hmax := Vector2(-INF, -INF)
		for poly_v in hole_polys:
			for p in (poly_v as PackedVector2Array):
				hmin = Vector2(minf(hmin.x, p.x), minf(hmin.y, p.y))
				hmax = Vector2(maxf(hmax.x, p.x), maxf(hmax.y, p.y))
		stairwell_rects.append(Rect2(hmin, hmax - hmin))

	# --- Stringers, handrails and flight lines.
	var stringer_lines: Array = []
	var handrail_segments: Array = []
	var handrail_posts := PackedVector3Array()
	var flights_out: Array = []
	for fl_v in flights:
		var fl: Dictionary = fl_v
		var s_uv: Vector2 = fl["s"]
		var e_uv: Vector2 = fl["e"]
		var side: Vector2 = fl["side"]
		var y0: float = float(fl["y0"]) + shift
		var y1: float = float(fl["y1"]) + shift
		flights_out.append({
			"start": frame.pt(s_uv.x, s_uv.y, y0),
			"end": frame.pt(e_uv.x, e_uv.y, y1),
		})
		for k in stringers:
			var off: float = 0.0
			if stringers > 1:
				off = -hw + width * float(k) / float(stringers - 1)
			var sp: Vector2 = s_uv + side * off
			var ep: Vector2 = e_uv + side * off
			stringer_lines.append(PackedVector3Array([frame.pt(sp.x, sp.y, y0), frame.pt(ep.x, ep.y, y1)]))
		if handrails:
			for sgn in [-1.0, 1.0]:
				var off2: float = float(sgn) * hw
				var sp2: Vector2 = s_uv + side * off2
				var ep2: Vector2 = e_uv + side * off2
				handrail_segments.append({
					"a": frame.pt(sp2.x, sp2.y, y0 + HANDRAIL_HEIGHT),
					"b": frame.pt(ep2.x, ep2.y, y1 + HANDRAIL_HEIGHT),
				})
				handrail_posts.append(frame.pt(sp2.x, sp2.y, y0))
				handrail_posts.append(frame.pt(ep2.x, ep2.y, y1))

	var walk_path := PackedVector3Array()
	if direction == "down":
		for i in range(walk_uv.size() - 1, -1, -1):
			var w: Array = walk_uv[i]
			walk_path.append(frame.pt(float(w[0]), float(w[1]), float(w[2]) - rise))
	else:
		for w in walk_uv:
			walk_path.append(frame.pt(float(w[0]), float(w[1]), float(w[2])))

	var bounds := Rect2()
	if bmin.x < INF:
		bounds = Rect2(bmin, bmax - bmin)

	return {
		"ok": errors.is_empty(),
		"errors": errors,
		"id": str(stair.get("id", "")),
		"kind": kind,
		"direction": direction,
		"rotation": rot,
		"turn": mirror,
		"position": [pos.x, pos.y],
		"width": width,
		"rise": rise,
		"run": run,
		"tread_depth": snappedf(d, 0.0001),
		"riser_height": snappedf(r, 0.0001),
		"n_risers": risers_out.size(),
		"n_treads": treads_out.size(),
		"stringers": stringers,
		"treads": treads_out,
		"risers": risers_out,
		"landings": landings_out,
		"flights": flights_out,
		"stringer_lines": stringer_lines,
		"handrail_segments": handrail_segments,
		"handrail_posts": handrail_posts,
		"walk_path": walk_path,
		"footprints": footprints,
		"stairwell_rects": stairwell_rects,
		"stairwell_polygons": hole_polys,
		"bounds": bounds,
	}


static func _surface(kind: String, uv: PackedVector2Array, z: float, flight: int, fa: Vector2, fb: Vector2, ba: Vector2, bb: Vector2) -> Dictionary:
	return {"type": kind, "uv": uv, "z": z, "flight": flight, "fa": fa, "fb": fb, "ba": ba, "bb": bb}


static func _rect_uv(u0: float, u1: float, v0: float, v1: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1)])


static func _winder_ray_point(pivot: Vector2, width: float, theta: float) -> Vector2:
	## Point where a ray at angle theta (in the (u, v) corner square, theta in [-90°, 0°]) from
	## the inside corner hits the far edges of the width x width corner square.
	var c: float = cos(theta)
	var s: float = sin(theta)
	var t: float = INF
	if c > 0.000001:
		t = minf(t, width / c)
	if s < -0.000001:
		t = minf(t, width / (-s))
	if t == INF:
		t = width
	return pivot + Vector2(c, s) * t
