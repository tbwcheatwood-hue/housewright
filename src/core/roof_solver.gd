extends RefCounted
class_name HWRoofSolver
## Parametric roof solver (Phase 3B). Pure, deterministic, headless-safe; no scene nodes.
##
## Model
## -----
## Every roof record expands into one or more rectangular "blocks". A block owns a footprint
## (with overhang) and a set of linear roof planes  y(x, z) = a*x + b*z + c.
##   - gable (ridgeAxis "x" or "z"): two planes rising from the eave walls to the ridge.
##   - hip: four planes (two slope planes + two end planes) at the same pitch.
##   - shed: one plane sloping from the high edge to the low eave (slopeDir "+x"|"-x"|"+z"|"-z").
##   - cross-gable / valley: a gable record with optional "wings" (extra gable blocks) AND/OR
##     several roof records on the same level. All blocks of a level are combined through a
##     max-envelope: at each plan point the visible roof surface is the HIGHEST block surface
##     that covers the point (each block surface is the min of its planes). Valleys and hips
##     appear automatically where the planes of neighbouring blocks meet.
##   - dormers (roof record "dormers" array): gable or shed mini-roof blocks sitting on the
##     main slope (same max-envelope rule -> valleys where the dormer planes meet the main
##     slope). Dormer fields: {type: "gable"|"shed", position: [x,z], width, depth,
##     rotation: 0, ridgeHeight?, height?, pitch?, overhang?}. Local frame: +u = width
##     direction (cos r, -sin r), +v = down-slope direction of the dormer face (sin r, cos r);
##     a gable dormer has its ridge along v, a shed dormer slopes down towards +v.
##
## Facets are exact convex polygon pieces: for plane p of block b,
##   region = footprint(b) ∩ {p <= every other plane of b}  minus  {footprint(b') ∩
##            {p <= every plane of b'} for every other block b'}   (convex-minus-convex).
## Shared edges between facets of different planes are classified as ridge / hip / valley by
## the sign of the plane gradient across the edge; boundary edges are eaves (low, horizontal),
## high edges or rakes (sloped). Gable walls are the triangular end walls of gable blocks
## (hidden ends inside a higher roof are omitted).
##
## Heights: baseHeight / ridgeHeight are world Y values when present (as in the v1 cabin
## roof). Without them the solver derives baseHeight from the level (elevation + ceiling)
## and ridgeHeight from "pitch" (rise / run, default 0.5) and the half span.
## Custom footprint polygons: accepted as convex polygons or simple polygons (triangulated);
## overhang extension is applied to rectangular footprints only. Units: metres.
##
## solve_all(project, level) -> {ok, missing, type, roof_id, roof_ids, base_y, ridge_y, pitch,
##   area_m2, ceiling_area_m2, facets, ceiling, ridges, hips, valleys, eaves, rakes,
##   gable_walls, blocks, dormers}
## Facet: {id, roof_id, block_index, plane_index, type ("gable"|"hip"|"shed"|"dormer"),
##   is_dormer, plane: [a,b,c], normal: Vector3, polygon: PackedVector2Array (plan, CCW),
##   polygon_3d: PackedVector3Array, area_m2, plan_area_m2, centroid: Vector2}
## Segments: {a: Vector3, b: Vector3, roof_id}; eaves/rakes also carry normal: Vector2
##   (outward plan normal) and block_index.

const Schema = preload("res://src/core/schema.gd")
const Geometry = preload("res://src/core/geometry.gd")

const SUPPORTED_TYPES := ["gable", "shed", "hip", "cross-gable", "valley"]
const EPS := 1e-5
const AREA_EPS := 1e-7
const SEG_EPS := 1e-4
const H_EPS := 0.003

# ---------------------------------------------------------------------------
# Small exact 2D helpers (plan coordinates: Vector2(x, z))
# ---------------------------------------------------------------------------

static func _area2(poly: PackedVector2Array) -> float:
	var s: float = 0.0
	var n: int = poly.size()
	for i in n:
		var p: Vector2 = poly[i]
		var q: Vector2 = poly[(i + 1) % n]
		s += p.x * q.y - q.x * p.y
	return s * 0.5

static func _ccw(poly: PackedVector2Array) -> PackedVector2Array:
	if _area2(poly) < 0.0:
		var out := PackedVector2Array()
		for i in range(poly.size() - 1, -1, -1):
			out.append(poly[i])
		return out
	return poly

static func _clean(poly: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in poly:
		if out.is_empty() or out[out.size() - 1].distance_to(p) > 1e-7:
			out.append(p)
	if out.size() >= 2 and out[0].distance_to(out[out.size() - 1]) <= 1e-7:
		out.remove_at(out.size() - 1)
	if out.size() < 3:
		return PackedVector2Array()
	return out

static func _centroid(poly: PackedVector2Array) -> Vector2:
	var c := Vector2.ZERO
	for p in poly:
		c += p
	return c / float(maxi(1, poly.size()))

static func _rect_poly(r: Rect2) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(r.position.x, r.position.y),
		Vector2(r.end.x, r.position.y),
		Vector2(r.end.x, r.end.y),
		Vector2(r.position.x, r.end.y),
	])

static func _clip(poly: PackedVector2Array, A: float, B: float, C: float, keep_le: bool) -> PackedVector2Array:
	## Clips a convex polygon by the half-plane A*x + B*z + C <= 0 (keep_le) or >= 0.
	if poly.size() < 3:
		return PackedVector2Array()
	var out := PackedVector2Array()
	var n: int = poly.size()
	for i in n:
		var p: Vector2 = poly[i]
		var q: Vector2 = poly[(i + 1) % n]
		var fp: float = A * p.x + B * p.y + C
		var fq: float = A * q.x + B * q.y + C
		var inp: bool = fp <= EPS if keep_le else fp >= -EPS
		var inq: bool = fq <= EPS if keep_le else fq >= -EPS
		if inp:
			out.append(p)
		if inp != inq:
			var den: float = fp - fq
			var t: float = clampf(fp / den, 0.0, 1.0) if absf(den) > 1e-12 else 0.0
			out.append(p + (q - p) * t)
	out = _clean(out)
	if out.size() < 3:
		return PackedVector2Array()
	return out

static func _convex_minus(a: PackedVector2Array, b: PackedVector2Array) -> Array:
	## Convex polygon a minus convex polygon b (both CCW) as a list of convex CCW polygons.
	var out: Array = []
	if a.size() < 3:
		return out
	if b.size() < 3:
		out.append(a)
		return out
	var rest: PackedVector2Array = a
	var nb: int = b.size()
	for i in nb:
		if rest.size() < 3:
			break
		var p0: Vector2 = b[i]
		var p1: Vector2 = b[(i + 1) % nb]
		var e: Vector2 = p1 - p0
		var nrm := Vector2(e.y, -e.x)
		if nrm.length() < 1e-9:
			continue
		nrm = nrm.normalized()
		# Outside of edge i: nrm . (p - p0) >= 0  <=>  (-nrm.x)*x + (-nrm.y)*z + nrm.p0 <= 0
		var A: float = -nrm.x
		var B: float = -nrm.y
		var C: float = nrm.dot(p0)
		var outside: PackedVector2Array = _clip(rest, A, B, C, true)
		if outside.size() >= 3 and absf(_area2(outside)) > AREA_EPS:
			out.append(_ccw(outside))
		rest = _clip(rest, A, B, C, false)
	return out

static func _point_in_convex(p: Vector2, poly: PackedVector2Array, tol: float = 1e-4) -> bool:
	## True when p is inside or on the boundary of a CCW convex polygon.
	var n: int = poly.size()
	for i in n:
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[(i + 1) % n]
		var e: Vector2 = b - a
		var cross: float = e.x * (p.y - a.y) - e.y * (p.x - a.x)
		if cross < -tol * maxf(1.0, e.length()):
			return false
	return true

static func _is_convex(poly: PackedVector2Array) -> bool:
	var n: int = poly.size()
	for i in n:
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[(i + 1) % n]
		var c: Vector2 = poly[(i + 2) % n]
		var cross: float = (b - a).x * (c - b).y - (b - a).y * (c - b).x
		if cross < -1e-7:
			return false
	return true

static func _footprint_pieces(poly_in: PackedVector2Array) -> Array:
	## Convex CCW pieces of a footprint polygon: [poly] when convex, triangles otherwise.
	if poly_in.size() < 3:
		return []
	if _is_convex(poly_in):
		return [_ccw(poly_in)]
	var idx: PackedInt32Array = Geometry2D.triangulate_polygon(poly_in)
	var out: Array = []
	for i in range(0, idx.size(), 3):
		var tri := PackedVector2Array([poly_in[idx[i]], poly_in[idx[i + 1]], poly_in[idx[i + 2]]])
		if absf(_area2(tri)) > AREA_EPS:
			out.append(_ccw(tri))
	return out

static func _offset_convex(poly: PackedVector2Array, d: float) -> PackedVector2Array:
	## Offsets a CCW convex polygon outward by d (miter joins).
	if absf(d) < 1e-9:
		return poly
	var n: int = poly.size()
	var lines: Array = []
	for i in n:
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[(i + 1) % n]
		var e: Vector2 = b - a
		if e.length() < 1e-9:
			continue
		var out_n := Vector2(e.y, -e.x).normalized()
		# line: out_n . p = out_n . a + d
		lines.append({"n": out_n, "k": out_n.dot(a) + d})
	var m: int = lines.size()
	var out := PackedVector2Array()
	for i in m:
		var l0: Dictionary = lines[(i - 1 + m) % m]
		var l1: Dictionary = lines[i]
		var n0: Vector2 = l0["n"]
		var n1: Vector2 = l1["n"]
		var det: float = n0.x * n1.y - n0.y * n1.x
		if absf(det) < 1e-9:
			continue
		var k0: float = float(l0["k"])
		var k1: float = float(l1["k"])
		out.append(Vector2((k0 * n1.y - k1 * n0.y) / det, (n0.x * k1 - n1.x * k0) / det))
	out = _clean(out)
	if out.size() < 3:
		return poly
	return _ccw(out)

static func _parse_footprint(project: Dictionary, r: Dictionary) -> Dictionary:
	## Returns {rect: Rect2, poly: PackedVector2Array, valid: bool}.
	var fp: Variant = r.get("footprint", null)
	if fp is Rect2:
		var rr: Rect2 = fp
		if rr.size.x <= 1e-4 or rr.size.y <= 1e-4:
			return {"rect": Rect2(), "poly": PackedVector2Array(), "valid": false}
		return {"rect": rr, "poly": _rect_poly(rr), "valid": true}
	if fp is Array and (fp as Array).size() == 4 and not ((fp as Array)[0] is Array):
		var a: float = float((fp as Array)[0])
		var b: float = float((fp as Array)[1])
		var c: float = float((fp as Array)[2])
		var d: float = float((fp as Array)[3])
		return _footprint_from_poly(PackedVector2Array([Vector2(a, b), Vector2(c, b), Vector2(c, d), Vector2(a, d)]))
	if fp is PackedVector2Array or fp is Array:
		var arr: Array = []
		if fp is PackedVector2Array:
			for p in (fp as PackedVector2Array):
				arr.append(p)
		else:
			for pv in (fp as Array):
				if pv is Array and (pv as Array).size() >= 2:
					arr.append(Vector2(float((pv as Array)[0]), float((pv as Array)[1])))
				elif pv is Vector2:
					arr.append(pv)
		if arr.size() >= 3:
			var poly := PackedVector2Array()
			for p in arr:
				poly.append(p)
			if _is_convex(poly):
				return _footprint_from_poly(poly)
			var bbox := Rect2(poly[0], Vector2.ZERO)
			for p in poly:
				bbox = bbox.expand(p)
			return {"rect": bbox, "poly": _ccw(poly), "valid": absf(_area2(poly)) > 1e-4}
	var ext: Rect2 = Geometry.exterior_bounds(project)
	return _footprint_from_poly(_rect_poly(ext))

static func _footprint_from_poly(poly: PackedVector2Array) -> Dictionary:
	var bbox := Rect2(poly[0], Vector2.ZERO)
	for p in poly:
		bbox = bbox.expand(p)
	return {"rect": bbox, "poly": _ccw(poly), "valid": absf(_area2(poly)) > 1e-4}

# ---------------------------------------------------------------------------
# Blocks
# ---------------------------------------------------------------------------

static func _planes_y(plane: Array, x: float, z: float) -> float:
	return float(plane[0]) * x + float(plane[1]) * z + float(plane[2])

static func _block_height(block: Dictionary, x: float, z: float) -> float:
	var best: float = INF
	for p in block["planes"]:
		best = minf(best, _planes_y(p, x, z))
	return best

static func _block_covers(block: Dictionary, p: Vector2) -> bool:
	for piece in block["pieces"]:
		if _point_in_convex(p, piece):
			return true
	return false

static func height_at(blocks: Array, x: float, z: float, skip_block: int = -1) -> float:
	## Visible roof height at plan (x, z) across all blocks (max envelope), or -INF outside.
	var p := Vector2(x, z)
	var best: float = -INF
	for i in blocks.size():
		if i == skip_block:
			continue
		var b: Dictionary = blocks[i]
		if _block_covers(b, p):
			best = maxf(best, _block_height(b, x, z))
	return best

static func _base_block_meta(r: Dictionary, roof_id: String, lid: String) -> Dictionary:
	return {
		"roof_id": roof_id,
		"level_id": lid,
		"material": str(r.get("material", "standing-seam")),
		"fascia": str(r.get("fasciaMaterial", "charcoal-metal")),
		"soffit": str(r.get("soffitMaterial", "cedar")),
		"thickness": float(r.get("thickness", 0.16)),
		"overhang": float(r.get("overhang", 0.62)),
		"gable_overhang": float(r.get("gableOverhang", 0.46)),
	}

static func _make_gable_block(meta: Dictionary, fp: Dictionary, axis: String, base_y: float, ridge_y: float, ext_rect: bool) -> Dictionary:
	var b: Dictionary = meta.duplicate(true)
	var rect: Rect2 = fp["rect"]
	var x0: float = rect.position.x
	var x1: float = rect.end.x
	var z0: float = rect.position.y
	var z1: float = rect.end.y
	var half: float = ((z1 - z0) * 0.5) if axis == "x" else ((x1 - x0) * 0.5)
	if half <= 1e-4:
		return {}
	var slope: float = (ridge_y - base_y) / half
	if slope <= 1e-6:
		return {}
	var cx: float = (x0 + x1) * 0.5
	var cz: float = (z0 + z1) * 0.5
	var planes: Array = []
	if axis == "x":
		# South plane (z >= cz): y = ridge - slope * (z - cz)  ->  (0, -slope, ridge + slope*cz)
		planes.append([0.0, -slope, ridge_y + slope * cz])
		planes.append([0.0, slope, ridge_y - slope * cz])
	else:
		# East plane (x >= cx): y = ridge - slope * (x - cx)
		planes.append([-slope, 0.0, ridge_y + slope * cx])
		planes.append([slope, 0.0, ridge_y - slope * cx])
	var oh: float = float(b["overhang"])
	var go: float = float(b["gable_overhang"])
	var my_rect := Rect2(x0, z0, x1 - x0, z1 - z0)
	var pieces: Array = []
	if ext_rect:
		var ext: Rect2
		if axis == "x":
			ext = Rect2(x0 - go, z0 - oh, (x1 - x0) + 2.0 * go, (z1 - z0) + 2.0 * oh)
		else:
			ext = Rect2(x0 - oh, z0 - go, (x1 - x0) + 2.0 * oh, (z1 - z0) + 2.0 * go)
		pieces.append(_rect_poly(ext))
	else:
		var wall_pieces: Array = _footprint_pieces(fp["poly"])
		pieces = wall_pieces
	var c_pieces: Array = []
	if ext_rect:
		if axis == "x":
			var cr := Rect2(x0 + 0.13, z0, (x1 - x0) - 0.26, z1 - z0)
			if cr.size.x > 1e-4:
				c_pieces.append(_rect_poly(cr))
		else:
			var cr2 := Rect2(x0, z0 + 0.13, x1 - x0, (z1 - z0) - 0.26)
			if cr2.size.y > 1e-4:
				c_pieces.append(_rect_poly(cr2))
	else:
		c_pieces = pieces
	b["type"] = "gable"
	b["is_dormer"] = false
	b["dormer_type"] = ""
	b["ridge_axis"] = axis
	b["wall_rect"] = my_rect
	b["base_y"] = base_y
	b["ridge_y"] = ridge_y
	b["slope"] = slope
	b["planes"] = planes
	b["pieces"] = pieces
	b["wall_pieces"] = _footprint_pieces(fp["poly"]) if not ext_rect else [_rect_poly(my_rect)]
	b["ceiling_pieces"] = c_pieces
	b["ext_rect"] = ext_rect
	return b

static func _make_hip_block(meta: Dictionary, fp: Dictionary, axis: String, base_y: float, ridge_y: float) -> Dictionary:
	var rect: Rect2 = fp["rect"]
	var x0: float = rect.position.x
	var x1: float = rect.end.x
	var z0: float = rect.position.y
	var z1: float = rect.end.y
	var lx: float = x1 - x0
	var lz: float = z1 - z0
	var half: float = (lz * 0.5) if axis == "x" else (lx * 0.5)
	if half <= 1e-4:
		return {}
	var slope: float = (ridge_y - base_y) / half
	if slope <= 1e-6:
		return {}
	var cx: float = (x0 + x1) * 0.5
	var cz: float = (z0 + z1) * 0.5
	var planes: Array = []
	if axis == "x":
		planes.append([0.0, -slope, ridge_y + slope * cz])   # south slope
		planes.append([0.0, slope, ridge_y - slope * cz])    # north slope
		planes.append([slope, 0.0, base_y - slope * x0])     # west end
		planes.append([-slope, 0.0, base_y + slope * x1])    # east end
	else:
		planes.append([-slope, 0.0, ridge_y + slope * cx])   # east slope
		planes.append([slope, 0.0, ridge_y - slope * cx])    # west slope
		planes.append([0.0, slope, base_y - slope * z0])     # south end
		planes.append([0.0, -slope, base_y + slope * z1])    # north end
	var b: Dictionary = meta.duplicate(true)
	var oh: float = float(b["overhang"])
	var ext := Rect2(x0 - oh, z0 - oh, lx + 2.0 * oh, lz + 2.0 * oh)
	var my_rect := Rect2(x0, z0, lx, lz)
	var crown := Rect2(x0 + 0.13, z0 + 0.13, lx - 0.26, lz - 0.26)
	b["type"] = "hip"
	b["is_dormer"] = false
	b["dormer_type"] = ""
	b["ridge_axis"] = axis
	b["wall_rect"] = my_rect
	b["base_y"] = base_y
	b["ridge_y"] = ridge_y
	b["slope"] = slope
	b["planes"] = planes
	b["pieces"] = [_rect_poly(ext)]
	b["wall_pieces"] = [_rect_poly(my_rect)]
	b["ceiling_pieces"] = [_rect_poly(crown)] if crown.size.x > 1e-4 and crown.size.y > 1e-4 else []
	b["ext_rect"] = true
	return b

static func _make_shed_block(meta: Dictionary, fp: Dictionary, dir: String, base_y: float, ridge_y: float) -> Dictionary:
	var rect: Rect2 = fp["rect"]
	var x0: float = rect.position.x
	var x1: float = rect.end.x
	var z0: float = rect.position.y
	var z1: float = rect.end.y
	if ridge_y <= base_y + 1e-6:
		return {}
	var d: String = dir if ["+x", "-x", "+z", "-z"].has(dir) else "+z"
	var a: float = 0.0
	var b_coef: float = 0.0
	var c: float = 0.0
	if d == "+x":
		var s: float = (ridge_y - base_y) / maxf(1e-4, x1 - x0)
		a = -s
		c = ridge_y + s * x0
	elif d == "-x":
		var s2: float = (ridge_y - base_y) / maxf(1e-4, x1 - x0)
		a = s2
		c = base_y - s2 * x0
	elif d == "+z":
		var s3: float = (ridge_y - base_y) / maxf(1e-4, z1 - z0)
		b_coef = -s3
		c = ridge_y + s3 * z0
	else:
		var s4: float = (ridge_y - base_y) / maxf(1e-4, z1 - z0)
		b_coef = s4
		c = base_y - s4 * z0
	var b: Dictionary = meta.duplicate(true)
	var oh: float = float(b["overhang"])
	var ext := Rect2(x0 - oh, z0 - oh, (x1 - x0) + 2.0 * oh, (z1 - z0) + 2.0 * oh)
	var my_rect := Rect2(x0, z0, x1 - x0, z1 - z0)
	var crown := Rect2(x0 + 0.13, z0 + 0.13, (x1 - x0) - 0.26, (z1 - z0) - 0.26)
	b["type"] = "shed"
	b["is_dormer"] = false
	b["dormer_type"] = ""
	b["ridge_axis"] = ""
	b["slope_dir"] = d
	b["wall_rect"] = my_rect
	b["base_y"] = base_y
	b["ridge_y"] = ridge_y
	b["slope"] = (ridge_y - base_y) / maxf(1e-4, (x1 - x0) if d.contains("x") else (z1 - z0))
	b["planes"] = [[a, b_coef, c]]
	b["pieces"] = [_rect_poly(ext)]
	b["wall_pieces"] = [_rect_poly(my_rect)]
	b["ceiling_pieces"] = [_rect_poly(crown)] if crown.size.x > 1e-4 and crown.size.y > 1e-4 else []
	b["ext_rect"] = true
	return b

static func _make_dormer_block(meta: Dictionary, d: Dictionary, blocks_so_far: Array, main_slope: float, missing: Array) -> Dictionary:
	var dtype: String = str(d.get("type", "gable")).to_lower()
	if not ["gable", "shed"].has(dtype):
		missing.append("Roof: dormer type \"%s\" is not supported." % dtype)
		return {}
	var px: float = 0.0
	var pz: float = 0.0
	var pos_v: Variant = d.get("position", null)
	if pos_v is Array and (pos_v as Array).size() >= 2:
		px = float((pos_v as Array)[0])
		pz = float((pos_v as Array)[1])
	elif d.get("rect", null) is Array and (d["rect"] as Array).size() == 4:
		var rr: Array = d["rect"]
		px = (float(rr[0]) + float(rr[2])) * 0.5
		pz = (float(rr[1]) + float(rr[3])) * 0.5
	else:
		missing.append("Roof: a dormer needs a position [x, z].")
		return {}
	var width: float = float(d.get("width", 1.6))
	var depth: float = float(d.get("depth", 1.8))
	if width <= 0.2 or depth <= 0.2:
		missing.append("Roof: dormer width and depth must be positive.")
		return {}
	var rot: float = float(d.get("rotation", 0.0))
	var u := Vector2(cos(rot), -sin(rot))
	var v := Vector2(sin(rot), cos(rot))
	var p := Vector2(px, pz)
	var main_h: float = height_at(blocks_so_far, px, pz)
	if is_inf(main_h):
		main_h = float(meta.get("base_y", 3.3))
	var sd: float = float(d.get("pitch", main_slope if main_slope > 1e-4 else 0.5))
	if sd <= 1e-4:
		sd = 0.5
	var ridge_y: float = float(d.get("ridgeHeight", main_h + float(d.get("height", 1.0))))
	var oh: float = float(d.get("overhang", 0.25))
	var hu: float = width * 0.5 + oh
	var hv: float = depth * 0.5 + oh
	var corners := PackedVector2Array()
	for c in [Vector2(-hu, -hv), Vector2(hu, -hv), Vector2(hu, hv), Vector2(-hu, hv)]:
		corners.append(p + u * c.x + v * c.y)
	corners = _ccw(corners)
	var planes: Array = []
	if dtype == "gable":
		# Ridge runs along local v at u = 0: y = ridge_y - sd * |u - p.u|.
		# Right plane (u >= 0): u_loc = (x-px)*u.x + (z-pz)*u.y = u.x*x + u.y*z - u0
		var u0: float = p.dot(u)
		planes.append([-sd * u.x, -sd * u.y, ridge_y + sd * u0])
		planes.append([sd * u.x, sd * u.y, ridge_y - sd * u0])
	else:
		# Shed dormer: high at local -v, low at local +v: y = ridge_y - sd * (v_loc + depth/2)
		var v0: float = p.dot(v)
		planes.append([-sd * v.x, -sd * v.y, ridge_y + sd * (v0 + depth * 0.5)])
	var b: Dictionary = meta.duplicate(true)
	b["type"] = "dormer"
	b["is_dormer"] = true
	b["dormer_type"] = dtype
	b["ridge_axis"] = "v" if dtype == "gable" else ""
	b["ridge_y"] = ridge_y
	b["slope"] = sd
	b["base_y"] = ridge_y - sd * hu if dtype == "gable" else ridge_y - sd * (depth + oh)
	b["planes"] = planes
	b["pieces"] = [corners]
	b["wall_pieces"] = []
	var wall_rect := Rect2(corners[0], Vector2.ZERO)
	for c in corners:
		wall_rect = wall_rect.expand(c)
	b["wall_rect"] = wall_rect
	b["ceiling_pieces"] = []
	b["ext_rect"] = false
	b["frame"] = {"p": p, "u": u, "v": v, "width": width, "depth": depth, "overhang": oh, "half_u": hu, "half_v": hv}
	return b

static func _build_blocks(project: Dictionary, roofs: Array, level: Dictionary) -> Dictionary:
	var blocks: Array = []
	var dormers: Array = []
	var missing: Array = []
	var lvl_elev: float = float(level.get("elevation_mm", 300)) / 1000.0
	var lvl_ceil: float = float(level.get("ceiling_height_mm", 2700)) / 1000.0
	var lid: String = str(level.get("id", ""))
	for rv in roofs:
		if not (rv is Dictionary):
			continue
		var r: Dictionary = rv
		var rtype: String = str(r.get("type", "gable")).to_lower()
		if not SUPPORTED_TYPES.has(rtype):
			missing.append("Roof %s: roof type \"%s\" is not supported." % [str(r.get("id", "")), rtype])
			continue
		var rid: String = str(r.get("id", "roof-main"))
		var meta: Dictionary = _base_block_meta(r, rid, lid)
		var fp: Dictionary = _parse_footprint(project, r)
		if not bool(fp["valid"]):
			missing.append("Roof %s: the roof footprint is empty or invalid." % rid)
			continue
		var base_y: float = float(r.get("baseHeight", lvl_elev + lvl_ceil))
		var pitch_default: float = float(r.get("pitch", 0.5))
		var main_block: Dictionary = {}
		if rtype == "gable" or rtype == "cross-gable" or rtype == "valley":
			var axis: String = str(r.get("ridgeAxis", "x")).to_lower()
			if axis != "z":
				axis = "x"
			var half_span: float = (fp["rect"].size.y * 0.5) if axis == "x" else (fp["rect"].size.x * 0.5)
			var ridge_y: float = float(r.get("ridgeHeight", base_y + pitch_default * half_span))
			if ridge_y <= base_y + 1e-6:
				missing.append("Roof %s: ridge height must be above the eave height." % rid)
				continue
			main_block = _make_gable_block(meta, fp, axis, base_y, ridge_y, bool(r.get("footprint", null) == null or r.get("footprint") is Rect2 or (r.get("footprint") is Array and (r.get("footprint") as Array).size() == 4 and not ((r.get("footprint") as Array)[0] is Array))))
		elif rtype == "hip":
			var axis2: String = str(r.get("ridgeAxis", "x" if fp["rect"].size.x >= fp["rect"].size.y else "z")).to_lower()
			if axis2 != "z":
				axis2 = "x"
			var half_span2: float = (fp["rect"].size.y * 0.5) if axis2 == "x" else (fp["rect"].size.x * 0.5)
			var ridge_y2: float = float(r.get("ridgeHeight", base_y + pitch_default * half_span2))
			if ridge_y2 <= base_y + 1e-6:
				missing.append("Roof %s: ridge height must be above the eave height." % rid)
				continue
			main_block = _make_hip_block(meta, fp, axis2, base_y, ridge_y2)
		else:
			var dir: String = str(r.get("slopeDir", "+z"))
			var span: float = fp["rect"].size.x if dir.contains("x") else fp["rect"].size.y
			var ridge_y3: float = float(r.get("ridgeHeight", base_y + pitch_default * span))
			if ridge_y3 <= base_y + 1e-6:
				missing.append("Roof %s: a shed roof needs ridgeHeight above baseHeight." % rid)
				continue
			main_block = _make_shed_block(meta, fp, dir, base_y, ridge_y3)
		if main_block.is_empty():
			missing.append("Roof %s: the roof could not be solved (invalid span or slope)." % rid)
			continue
		main_block["is_main"] = blocks.is_empty() or (rtype != "gable" and rtype != "hip" and rtype != "shed")
		main_block["roof_index"] = blocks.size()
		blocks.append(main_block)
		# Wings (cross-gable / intersecting valleys inside one record).
		for wv in r.get("wings", []):
			if not (wv is Dictionary):
				continue
			var w: Dictionary = wv
			var wmeta: Dictionary = meta.duplicate(true)
			for k in ["overhang", "gable_overhang", "thickness", "material", "fascia", "soffit"]:
				var src_key: String = "overhang" if k == "overhang" else ("gableOverhang" if k == "gable_overhang" else ("thickness" if k == "thickness" else ("material" if k == "material" else ("fasciaMaterial" if k == "fascia" else "soffitMaterial"))))
				if w.has(src_key):
					wmeta[k] = float(w[src_key]) if k in ["overhang", "gable_overhang", "thickness"] else str(w[src_key])
			var wfp: Dictionary = _parse_footprint(project, w)
			if not bool(wfp["valid"]):
				missing.append("Roof %s: a wing footprint is invalid." % rid)
				continue
			var waxis: String = str(w.get("ridgeAxis", "x")).to_lower()
			if waxis != "z":
				waxis = "x"
			var wbase: float = float(w.get("baseHeight", base_y))
			var whalf: float = (wfp["rect"].size.y * 0.5) if waxis == "x" else (wfp["rect"].size.x * 0.5)
			var wridge: float = float(w.get("ridgeHeight", wbase + float(w.get("pitch", pitch_default)) * whalf))
			var wblock: Dictionary = _make_gable_block(wmeta, wfp, waxis, wbase, wridge, true)
			if wblock.is_empty():
				missing.append("Roof %s: a wing roof could not be solved." % rid)
				continue
			wblock["is_main"] = false
			wblock["roof_index"] = blocks.size()
			blocks.append(wblock)
		# Dormers.
		var main_slope: float = float(main_block.get("slope", pitch_default))
		for dv in r.get("dormers", []):
			if not (dv is Dictionary):
				continue
			var dmeta: Dictionary = meta.duplicate(true)
			dmeta["base_y"] = float(r.get("baseHeight", lvl_elev + lvl_ceil))
			var dblock: Dictionary = _make_dormer_block(dmeta, dv, blocks, main_slope, missing)
			if dblock.is_empty():
				continue
			dblock["is_main"] = false
			dblock["roof_index"] = blocks.size()
			blocks.append(dblock)
			dormers.append({"block_index": blocks.size() - 1, "roof_id": rid, "type": str(dblock["dormer_type"]), "frame": dblock["frame"], "ridge_y": float(dblock["ridge_y"]), "base_y": float(dblock["base_y"]), "slope": float(dblock["slope"]), "thickness": float(dblock["thickness"])})
	return {"blocks": blocks, "dormers": dormers, "missing": missing}

# ---------------------------------------------------------------------------
# Facets, ceiling, edges, gable walls
# ---------------------------------------------------------------------------

static func _regions_for_plane(blocks: Array, bi: int, pi: int, base_pieces: Array) -> Array:
	var blk: Dictionary = blocks[bi]
	var planes: Array = blk["planes"]
	var p: Array = planes[pi]
	var regs: Array = []
	for piece in base_pieces:
		var poly: PackedVector2Array = piece
		for qi in planes.size():
			if qi == pi:
				continue
			var q: Array = planes[qi]
			poly = _clip(poly, float(p[0]) - float(q[0]), float(p[1]) - float(q[1]), float(p[2]) - float(q[2]), true)
			if poly.size() < 3:
				break
		if poly.size() >= 3 and absf(_area2(poly)) > AREA_EPS:
			regs.append(_ccw(poly))
	if regs.is_empty():
		return []
	for bj in blocks.size():
		if bj == bi:
			continue
		var other: Dictionary = blocks[bj]
		var oplanes: Array = other["planes"]
		for opiece in other["pieces"]:
			var h: PackedVector2Array = opiece
			for q in oplanes:
				h = _clip(h, float(p[0]) - float(q[0]), float(p[1]) - float(q[1]), float(p[2]) - float(q[2]), true)
				if h.size() < 3:
					break
			if h.size() < 3 or absf(_area2(h)) <= AREA_EPS:
				continue
			h = _ccw(h)
			var next: Array = []
			for reg in regs:
				next.append_array(_convex_minus(reg, h))
			regs = next
			if regs.is_empty():
				break
		if regs.is_empty():
			break
	return regs

static func _compute_facets(blocks: Array) -> Array:
	var facets: Array = []
	for bi in blocks.size():
		var blk: Dictionary = blocks[bi]
		var planes: Array = blk["planes"]
		for pi in planes.size():
			var regs: Array = _regions_for_plane(blocks, bi, pi, blk["pieces"])
			if regs.is_empty():
				continue
			var p: Array = planes[pi]
			var a: float = float(p[0])
			var b: float = float(p[1])
			var c: float = float(p[2])
			var sq: float = sqrt(1.0 + a * a + b * b)
			var nrm := Vector3(-a, 1.0, -b) / sq
			var idx: int = 0
			for reg in regs:
				var poly: PackedVector2Array = reg
				var p3 := PackedVector3Array()
				for pt in poly:
					p3.append(Vector3(pt.x, a * pt.x + b * pt.y + c, pt.y))
				var area: float = absf(_area2(poly)) * sq
				if area < AREA_EPS:
					continue
				facets.append({
					"id": "facet:%s:b%d:p%d:%d" % [str(blk["roof_id"]), bi, pi, idx],
					"roof_id": str(blk["roof_id"]),
					"block_index": bi,
					"plane_index": pi,
					"type": str(blk["type"]),
					"is_dormer": bool(blk["is_dormer"]),
					"plane": [a, b, c],
					"normal": nrm,
					"polygon": poly,
					"polygon_3d": p3,
					"area_m2": area,
					"plan_area_m2": absf(_area2(poly)),
					"centroid": _centroid(poly),
				})
				idx += 1
	return facets

static func _compute_ceiling(blocks: Array) -> Array:
	var out: Array = []
	for bi in blocks.size():
		var blk: Dictionary = blocks[bi]
		if bool(blk["is_dormer"]):
			continue
		var planes: Array = blk["planes"]
		var cpieces: Array = blk.get("ceiling_pieces", [])
		if cpieces.is_empty():
			continue
		for pi in planes.size():
			var regs: Array = _regions_for_plane(blocks, bi, pi, cpieces)
			if regs.is_empty():
				continue
			var p: Array = planes[pi]
			var a: float = float(p[0])
			var b: float = float(p[1])
			var c: float = float(p[2])
			var sq: float = sqrt(1.0 + a * a + b * b)
			var idx: int = 0
			for reg in regs:
				var poly: PackedVector2Array = reg
				var p3 := PackedVector3Array()
				for pt in poly:
					p3.append(Vector3(pt.x, a * pt.x + b * pt.y + c, pt.y))
				var area: float = absf(_area2(poly)) * sq
				if area < AREA_EPS:
					continue
				out.append({"id": "ceil:%s:b%d:p%d:%d" % [str(blk["roof_id"]), bi, pi, idx], "roof_id": str(blk["roof_id"]), "block_index": bi, "plane_index": pi, "plane": [a, b, c], "normal": Vector3(-a, 1.0, -b) / sq, "polygon": poly, "polygon_3d": p3, "area_m2": area})
				idx += 1
	return out

static func _segment_in_convex(a: Vector2, b: Vector2, poly: PackedVector2Array) -> Array:
	## Clips segment a-b to a CCW convex polygon. Returns [p0, p1] or [].
	var d: Vector2 = b - a
	var t0: float = 0.0
	var t1: float = 1.0
	var n: int = poly.size()
	for i in n:
		var e0: Vector2 = poly[i]
		var e1: Vector2 = poly[(i + 1) % n]
		var edge: Vector2 = e1 - e0
		# inside: cross(edge, p - e0) >= 0
		var c0: float = edge.x * (a.y - e0.y) - edge.y * (a.x - e0.x)
		var cd: float = edge.x * d.y - edge.y * d.x
		if absf(cd) < 1e-12:
			if c0 < -SEG_EPS:
				return []
			continue
		var t: float = -c0 / cd
		if cd > 0.0:
			t0 = maxf(t0, t)
		else:
			t1 = minf(t1, t)
		if t0 > t1 + 1e-9:
			return []
	var p0: Vector2 = a + d * t0
	var p1: Vector2 = a + d * t1
	if p0.distance_to(p1) < 1e-4:
		return []
	return [p0, p1]

static func _seg_key(a: Vector3, b: Vector3) -> String:
	var ka := "%.3f,%.3f,%.3f" % [a.x, a.y, a.z]
	var kb := "%.3f,%.3f,%.3f" % [b.x, b.y, b.z]
	return (ka + "|" + kb) if ka < kb else (kb + "|" + ka)

static func _classify_segments(facets: Array) -> Dictionary:
	var ridge_keys: Dictionary = {}
	var hips: Array = []
	var valleys: Array = []
	var hip_keys: Dictionary = {}
	var valley_keys: Dictionary = {}
	for i in facets.size():
		var fi: Dictionary = facets[i]
		var pi: Array = fi["plane"]
		var poly_i: PackedVector2Array = fi["polygon"]
		var ci: Vector2 = fi["centroid"]
		var ni: int = poly_i.size()
		for j in facets.size():
			if j == i:
				continue
			var fj: Dictionary = facets[j]
			if int(fj["block_index"]) != int(fi["block_index"]) and int(fj["plane_index"]) < 0:
				continue
			var pj: Array = fj["plane"]
			var da: float = float(pi[0]) - float(pj[0])
			var db: float = float(pi[1]) - float(pj[1])
			if absf(da) < 1e-7 and absf(db) < 1e-7:
				continue
			var poly_j: PackedVector2Array = fj["polygon"]
			for e in ni:
				var a2: Vector2 = poly_i[e]
				var b2: Vector2 = poly_i[(e + 1) % ni]
				if a2.distance_to(b2) < 1e-4:
					continue
				var on_a: float = _planes_y(pi, a2.x, a2.y) - _planes_y(pj, a2.x, a2.y)
				var on_b: float = _planes_y(pi, b2.x, b2.y) - _planes_y(pj, b2.x, b2.y)
				if absf(on_a) > H_EPS or absf(on_b) > H_EPS:
					continue
				var seg: Array = _segment_in_convex(a2, b2, poly_j)
				if seg.is_empty():
					continue
				var s0: Vector2 = seg[0]
				var s1: Vector2 = seg[1]
				if s0.distance_to(s1) < 0.01:
					continue
				var y0: float = _planes_y(pi, s0.x, s0.y)
				var y1: float = _planes_y(pi, s1.x, s1.y)
				var a3 := Vector3(s0.x, y0, s0.y)
				var b3 := Vector3(s1.x, y1, s1.y)
				var key: String = _seg_key(a3, b3)
				var mid: Vector2 = (s0 + s1) * 0.5
				var dir: Vector2 = (s1 - s0).normalized()
				var n: Vector2 = Vector2(dir.y, -dir.x)
				if (ci - mid).dot(n) < 0.0:
					n = -n
				var gi: float = Vector2(float(pi[0]), float(pi[1])).dot(n)
				if absf(gi) < 1e-6:
					continue
				var entry: Dictionary = {"a": a3, "b": b3, "roof_id": str(fi["roof_id"]), "block_index": int(fi["block_index"])}
				if gi < 0.0:
					# Convex edge (ridge or hip): height drops moving into facet i.
					if absf(y0 - y1) < 0.01:
						if not ridge_keys.has(key):
							ridge_keys[key] = entry
					else:
						if not hip_keys.has(key):
							hip_keys[key] = entry
							hips.append(entry)
				else:
					if not valley_keys.has(key):
						valley_keys[key] = entry
						valleys.append(entry)
	return {"ridge": ridge_keys.values(), "hip": hips, "valley": valleys}

static func _boundary_edges(facets: Array) -> Dictionary:
	var eaves: Array = []
	var rakes: Array = []
	var eave_keys: Dictionary = {}
	var rake_keys: Dictionary = {}
	for i in facets.size():
		var fi: Dictionary = facets[i]
		var pi: Array = fi["plane"]
		var poly: PackedVector2Array = fi["polygon"]
		var cy: float = _planes_y(pi, float((fi["centroid"] as Vector2).x), float((fi["centroid"] as Vector2).y))
		var n: int = poly.size()
		for e in n:
			var a2: Vector2 = poly[e]
			var b2: Vector2 = poly[(e + 1) % n]
			if a2.distance_to(b2) < 1e-4:
				continue
			var mid: Vector2 = (a2 + b2) * 0.5
			var boundary: bool = true
			for j in facets.size():
				if j == i:
					continue
				var fj: Dictionary = facets[j]
				if int(fj["block_index"]) == int(fi["block_index"]) and int(fj["plane_index"]) == int(fi["plane_index"]):
					# Same plane: only treat as shared boundary when the neighbour really abuts.
					pass
				if _point_in_convex(mid, fj["polygon"], 2e-4):
					boundary = false
					break
			if not boundary:
				continue
			var y0: float = _planes_y(pi, a2.x, a2.y)
			var y1: float = _planes_y(pi, b2.x, b2.y)
			var edge: Vector2 = b2 - a2
			var outward: Vector2 = Vector2(edge.y, -edge.x).normalized()
			var a3 := Vector3(a2.x, y0, a2.y)
			var b3 := Vector3(b2.x, y1, b2.y)
			var key: String = _seg_key(a3, b3)
			var entry: Dictionary = {"a": a3, "b": b3, "normal": outward, "roof_id": str(fi["roof_id"]), "block_index": int(fi["block_index"]), "block_type": str(fi["type"]), "is_dormer": bool(fi["is_dormer"]), "plane": pi, "centroid": fi["centroid"]}
			if absf(y0 - y1) < 0.01:
				if (y0 + y1) * 0.5 < cy - 0.001:
					if not eave_keys.has(key):
						eave_keys[key] = entry
						eaves.append(entry)
			else:
				if not rake_keys.has(key):
					rake_keys[key] = entry
					rakes.append(entry)
	return {"eave": eaves, "rake": rakes}

static func _gable_walls(blocks: Array) -> Array:
	var out: Array = []
	for bi in blocks.size():
		var blk: Dictionary = blocks[bi]
		if str(blk["type"]) != "gable" or bool(blk["is_dormer"]):
			continue
		var rect: Rect2 = blk["wall_rect"]
		var axis: String = str(blk.get("ridge_axis", "x"))
		var sides: Array = []
		if axis == "x":
			var zc: float = (rect.position.y + rect.end.y) * 0.5
			sides.append({"side": "west", "at": rect.position.x, "span": [rect.position.y, rect.end.y], "center": zc})
			sides.append({"side": "east", "at": rect.end.x, "span": [rect.position.y, rect.end.y], "center": zc})
		else:
			var xc: float = (rect.position.x + rect.end.x) * 0.5
			sides.append({"side": "south", "at": rect.position.y, "span": [rect.position.x, rect.end.x], "center": xc})
			sides.append({"side": "north", "at": rect.end.y, "span": [rect.position.x, rect.end.x], "center": xc})
		for s in sides:
			var entry: Dictionary = {
				"block_index": bi, "roof_id": str(blk["roof_id"]), "side": str(s["side"]), "axis": axis,
				"at": float(s["at"]), "span": s["span"], "base_y": float(blk["base_y"]),
				"apex_y": float(blk["ridge_y"]), "center": float(s["center"]), "slope": float(blk["slope"]),
				"is_main": bool(blk.get("is_main", false)),
			}
			# Hidden when another block covers this end and rises above the gable apex there.
			var apex_pt: Vector2 = Vector2(float(s["center"]), float(s["center"]))
			var probe: Vector2
			var mid_span: float = (float((s["span"] as Array)[0]) + float((s["span"] as Array)[1])) * 0.5
			if axis == "x":
				probe = Vector2(float(s["at"]), mid_span)
			else:
				probe = Vector2(mid_span, float(s["at"]))
			var hide: bool = false
			for bj in blocks.size():
				if bj == bi:
					continue
				var other: Dictionary = blocks[bj]
				if bool(other["is_dormer"]):
					continue
				if _block_covers(other, probe) and float(other["ridge_y"]) > float(blk["ridge_y"]) + 0.02:
					hide = true
					break
			if hide:
				continue
			if axis == "x":
				var poly := PackedVector2Array([Vector2(float((s["span"] as Array)[0]), float(blk["base_y"])), Vector2(float((s["span"] as Array)[1]), float(blk["base_y"])), Vector2(float(s["center"]), float(blk["ridge_y"]))])
				entry["polygon_span_y"] = poly
			else:
				var poly2 := PackedVector2Array([Vector2(float((s["span"] as Array)[0]), float(blk["base_y"])), Vector2(float((s["span"] as Array)[1]), float(blk["base_y"])), Vector2(float(s["center"]), float(blk["ridge_y"]))])
				entry["polygon_span_y"] = poly2
			out.append(entry)
	return out

# ---------------------------------------------------------------------------
# Public entry points
# ---------------------------------------------------------------------------

static func solve(project: Dictionary, roof: Dictionary, level: Dictionary = {}) -> Dictionary:
	return solve_roofs(project, [roof], level)

static func solve_all(project: Dictionary, level: Dictionary = {}) -> Dictionary:
	var roofs: Array = []
	var lid: String = str(level.get("id", ""))
	for r in project.get("roofs", []):
		if not (r is Dictionary):
			continue
		if lid == "" or Schema.entity_level_id(project, "roofs", r) == lid:
			roofs.append(r)
	return solve_roofs(project, roofs, level)

static func _fallback_level(project: Dictionary, level: Dictionary) -> Dictionary:
	if not level.is_empty():
		return level
	var lv: Array = project.get("levels", [])
	if lv.size() > 0 and lv[0] is Dictionary:
		return lv[0]
	return {"elevation_mm": 300, "ceiling_height_mm": 2700, "floor_thickness_mm": 300}

static func solve_roofs(project: Dictionary, roofs: Array, level: Dictionary = {}) -> Dictionary:
	var lvl: Dictionary = _fallback_level(project, level)
	if roofs.is_empty():
		return {"ok": true, "missing": [], "type": "", "roof_id": "", "roof_ids": [], "base_y": 0.0, "ridge_y": 0.0, "pitch": 0.0, "area_m2": 0.0, "ceiling_area_m2": 0.0, "facets": [], "ceiling": [], "ridges": [], "hips": [], "valleys": [], "eaves": [], "rakes": [], "gable_walls": [], "blocks": [], "dormers": [], "has_main": false}
	var built: Dictionary = _build_blocks(project, roofs, lvl)
	var blocks: Array = built["blocks"]
	var missing: Array = built["missing"]
	var facets: Array = _compute_facets(blocks)
	var ceiling: Array = _compute_ceiling(blocks)
	var segs: Dictionary = _classify_segments(facets)
	var bounds: Dictionary = _boundary_edges(facets)
	var gables: Array = _gable_walls(blocks)
	var area: float = 0.0
	for f in facets:
		area += float(f["area_m2"])
	var carea: float = 0.0
	for c in ceiling:
		carea += float(c["area_m2"])
	var main: Dictionary = blocks[0] if blocks.size() > 0 else {}
	var used: Array = []
	for b in blocks:
		var rid: String = str(b["roof_id"])
		if not used.has(rid):
			used.append(rid)
	return {
		"ok": missing.is_empty() and not facets.is_empty(),
		"missing": missing,
		"type": str(main.get("type", "")),
		"roof_id": str(main.get("roof_id", "")),
		"roof_ids": used,
		"base_y": float(main.get("base_y", 0.0)),
		"ridge_y": float(main.get("ridge_y", 0.0)),
		"pitch": float(main.get("slope", 0.0)),
		"area_m2": area,
		"ceiling_area_m2": carea,
		"facets": facets,
		"ceiling": ceiling,
		"ridges": segs["ridge"],
		"hips": segs["hip"],
		"valleys": segs["valley"],
		"eaves": bounds["eave"],
		"rakes": bounds["rake"],
		"gable_walls": gables,
		"blocks": blocks,
		"dormers": built["dormers"],
		"has_main": not main.is_empty(),
	}
