extends RefCounted
class_name HWTakeoff
## Real-time quantity takeoff and estimate for Housewright (Phase 2A).
##
## Lumber and concrete quantities come straight from the deterministic `members` list emitted by
## the structure builder (src/scene/builders/member_log.gd). Sheet goods, finishes, roofing and
## rebar estimates are derived from the project geometry with the documented formulas below.
## The unit price catalog lives in assets/data/unit_prices.default.json; user overrides are saved
## to user://unit_prices.json (or an explicit path). Prices are editable placeholders for early
## estimating only, never quotes.
##
## Everything here is pure and synchronous so it can run headless in tests and in the UI.
##
## Formulas and rules (all documented so the numbers can be checked by hand):
##  - Lumber: members are grouped by nominal size and by stock length. Stock lengths are even feet
##    from 8 ft to 24 ft; a piece is rounded up to the next even foot and at least 8 ft. A cut
##    longer than 24 ft is counted as several 24 ft stock pieces (for example 44 ft = 2 pieces).
##    Pieces with waste = ceil(qty * (1 + waste% / 100)).
##    Piece price = nominal board feet of the stock length * catalog price per board foot.
##  - Wall sheathing: exterior walls only, outside face. Area = length * height minus openings
##    clipped to the wall height. Sheets = ceil(area / 2.9729 m2 per 4x8 sheet).
##  - Roof sheathing: all solver roof facets (gable, shed, hip, valley and dormer planes) with
##    overhang, from HWRoofSolver.solve_all(project) (legacy gable formula as fallback).
##  - Roofing: the same roof area in squares (1 square = 100 sq ft = 9.2903 m2).
##  - Subfloor: inner rectangle of the exterior footprint (exterior bounds grown by -0.16 m),
##    sheets of 4x8.
##  - Drywall: interior wall faces (two faces per interior wall, one per exterior wall) minus
##    openings, plus the gable ceiling (two planes inside the exterior walls) once.
##  - Flooring: room areas from HWGeometry.compute_rooms, grouped by floor material, in sq ft.
##  - Concrete: the volume_m3 recorded on concrete members, converted to cubic yards
##    (1 m3 = 1.30795 yd3), split by slab / footing / pier.
##  - Rebar: #4 bars, 10 ft sticks: two continuous bars along the perimeter footings plus one
##    stick per pile/pier (documented estimate, not a structural schedule).
##  - MEP: plan length of every mepRun; electrical wire counts 3 conductors per run; plumbing
##    pipe and HVAC duct count their run length.
##  - Waste defaults: 7 % lumber, 10 % sheet goods and finishes, 5 % rebar and MEP.
##  - Stud on-centre spacing is whatever the framing builder actually places (0.6 m / 23.6 in
##    in framing_builder.gd, reported as stud_oc_mm = 600). It is not varied by this module.

const Schema = preload("res://src/core/schema.gd")
const Geometry = preload("res://src/core/geometry.gd")
const MemberLog = preload("res://src/scene/builders/member_log.gd")
const RoofBuilder = preload("res://src/scene/builders/roof_builder.gd")
const RoofSolver = preload("res://src/core/roof_solver.gd")
const StructureBuilder = preload("res://src/scene/structure_builder.gd")
const MEPBuilder = preload("res://src/scene/builders/mep_builder.gd")

const DEFAULT_PRICES_PATH := "res://assets/data/unit_prices.default.json"
const USER_PRICES_PATH := "user://unit_prices.json"
const TAKEOFF_SCHEMA := 1

const SHEET_W_M := 1.2192
const SHEET_H_M := 2.4384
const SHEET_M2 := 1.2192 * 2.4384
const SQFT_PER_M2 := 10.7639104
const M3_TO_YD3 := 1.3079506
const ROOFING_SQUARE_M2 := 9.290304
const REBAR_STICK_M := 3.048
const REBAR_WASTE_PCT := 5.0
const MEP_WASTE_PCT := 5.0
const WIRE_PER_RUN := 3.0
const STUD_OC_MM := 600.0
const STOCK_MIN_FT := 8
const STOCK_MAX_FT := 24
const STOCK_STEP_FT := 2

const DEFAULT_LUMBER_WASTE_PCT := 7.0
const DEFAULT_SHEET_WASTE_PCT := 10.0

const GROUP_ORDER: Array[String] = ["lumber", "sheet", "finish", "site", "mep"]
const GROUP_LABELS: Dictionary = {
	"lumber": "Lumber",
	"sheet": "Sheet goods & roofing",
	"finish": "Finishes",
	"site": "Site & foundation",
	"mep": "MEP",
}
const NOMINAL_ORDER: Array[String] = ["2x4", "2x6", "2x8", "2x10", "2x12", "1x6", "4x4", "6x6"]
const MAX_MEMBER_CACHE := 3

static var _members_cache: Dictionary = {}
static var _members_cache_order: Array[String] = []

# ---------------------------------------------------------------------------
# Unit price catalog
# ---------------------------------------------------------------------------

static func _empty_item() -> Dictionary:
	return {"label": "", "unit": "", "price": 0.0}

static func _normalise_item(raw: Variant, base: Dictionary = {}) -> Dictionary:
	var out: Dictionary = base.duplicate(true) if not base.is_empty() else _empty_item()
	if raw is float or raw is int:
		var p: float = maxf(0.0, float(raw))
		out["price"] = snappedf(p, 0.0001)
		return out
	if not (raw is Dictionary):
		return out
	var d: Dictionary = raw
	if d.has("price") and (d["price"] is float or d["price"] is int):
		out["price"] = snappedf(maxf(0.0, float(d["price"])), 0.0001)
	if d.has("label") and str(d["label"]).strip_edges() != "":
		out["label"] = str(d["label"])
	if d.has("unit") and str(d["unit"]).strip_edges() != "":
		out["unit"] = str(d["unit"])
	return out

static func _parse_catalog(text: String) -> Dictionary:
	var json := JSON.new()
	var parsed: Variant = json.data if json.parse(text) == OK else null
	if not (parsed is Dictionary):
		return {}
	var d: Dictionary = parsed
	if not (d.get("items", null) is Dictionary):
		return {}
	var items: Dictionary = {}
	var raw_items: Dictionary = d["items"]
	var keys: Array = raw_items.keys()
	keys.sort()
	for k in keys:
		items[str(k)] = _normalise_item(raw_items[k])
	var version: int = int(d.get("version", 1))
	var currency: String = str(d.get("currency", "USD")).strip_edges()
	if currency == "":
		currency = "USD"
	return {
		"version": version,
		"currency": currency,
		"note": str(d.get("note", "")),
		"items": items,
		"override_path": "",
		"overridden_keys": [],
		"warning": "",
	}

static func load_default_prices() -> Dictionary:
	## Default catalog from assets/data/unit_prices.default.json (no user override merged).
	var text: String = FileAccess.get_file_as_string(DEFAULT_PRICES_PATH)
	if text == "":
		return {
			"version": 1, "currency": "USD", "note": "", "items": {},
			"override_path": "", "overridden_keys": [],
			"warning": "Default unit price catalog was not found at %s." % DEFAULT_PRICES_PATH,
		}
	var cat: Dictionary = _parse_catalog(text)
	if cat.is_empty():
		return {
			"version": 1, "currency": "USD", "note": "", "items": {},
			"override_path": "", "overridden_keys": [],
			"warning": "Default unit price catalog is not valid JSON with an items map.",
		}
	return cat

static func load_prices(override_path: String = "") -> Dictionary:
	## Default catalog merged with a user override. An empty override_path means
	## user://unit_prices.json (used only when that file exists). The override may be a full
	## {items: {...}} catalog, a partial {items: {...}} patch, or a flat {key: price} map.
	## A missing override file is not an error; a malformed one sets `warning` and is ignored.
	var cat: Dictionary = load_default_prices()
	var path: String = override_path.strip_edges()
	if path == "":
		path = USER_PRICES_PATH
	cat["override_path"] = path
	if not FileAccess.file_exists(path):
		return cat
	var text: String = FileAccess.get_file_as_string(path)
	if text == "":
		cat["warning"] = "Price override file is empty or unreadable: %s" % path
		return cat
	var json := JSON.new()
	var parsed: Variant = json.data if json.parse(text) == OK else null
	if not (parsed is Dictionary):
		cat["warning"] = "Price override is not valid JSON: %s" % path
		return cat
	var d: Dictionary = parsed
	var patch: Dictionary = {}
	if d.get("items", null) is Dictionary:
		patch = d["items"]
		if d.has("currency") and str(d["currency"]).strip_edges() != "":
			cat["currency"] = str(d["currency"]).strip_edges()
	else:
		for k in d.keys():
			var v: Variant = d[k]
			if v is float or v is int or v is Dictionary:
				patch[str(k)] = v
	var items: Dictionary = cat["items"]
	var overridden: Array[String] = []
	var keys: Array = patch.keys()
	keys.sort()
	for k in keys:
		var key: String = str(k)
		var raw: Variant = patch[k]
		if raw is Dictionary and not ((raw as Dictionary).has("price") or (raw as Dictionary).has("label") or (raw as Dictionary).has("unit")):
			continue
		if not (raw is float or raw is int or raw is Dictionary):
			continue
		var base: Dictionary = items.get(key, {})
		var merged: Dictionary = _normalise_item(raw, base)
		if merged.is_empty() or (base.is_empty() and not (raw is Dictionary)):
			continue
		if base.is_empty():
			merged = _normalise_item(raw, _empty_item())
		items[key] = merged
		if not overridden.has(key):
			overridden.append(key)
	cat["items"] = items
	cat["overridden_keys"] = overridden
	return cat

static func save_user_prices(prices: Dictionary, path: String = "") -> Dictionary:
	## Writes the user override file (default user://unit_prices.json).
	## Returns {ok, error, path, items_written}.
	var target: String = path.strip_edges()
	if target == "":
		target = USER_PRICES_PATH
	if target.begins_with("res://"):
		return {"ok": false, "error": "Refusing to write prices inside the app folder (res://).", "path": target, "items_written": 0}
	if not (prices.get("items", null) is Dictionary):
		return {"ok": false, "error": "Prices need an items dictionary.", "path": target, "items_written": 0}
	var items_in: Dictionary = prices["items"]
	var items: Dictionary = {}
	var keys: Array = items_in.keys()
	keys.sort()
	for k in keys:
		var raw: Variant = items_in[k]
		if raw is Dictionary and (raw as Dictionary).has("price"):
			var pv: Variant = (raw as Dictionary)["price"]
			if not (pv is float or pv is int):
				return {"ok": false, "error": "Price for %s must be a number." % str(k), "path": target, "items_written": 0}
			if float(pv) < 0.0:
				return {"ok": false, "error": "Price for %s cannot be negative." % str(k), "path": target, "items_written": 0}
		items[str(k)] = _normalise_item(raw)
	var currency: String = str(prices.get("currency", "USD")).strip_edges()
	if currency == "":
		currency = "USD"
	var doc: Dictionary = {
		"version": 1,
		"currency": currency,
		"note": "Housewright user price override. Only the entries listed here replace the defaults.",
		"items": items,
	}
	var abs_path: String = target
	if target.begins_with("user://") or target.begins_with("res://"):
		abs_path = ProjectSettings.globalize_path(target)
	var dir_abs: String = abs_path.get_base_dir()
	if dir_abs != "" and not DirAccess.dir_exists_absolute(dir_abs):
		DirAccess.make_dir_recursive_absolute(dir_abs)
	var f: FileAccess = FileAccess.open(abs_path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "error": "Could not write %s (error %d)." % [target, FileAccess.get_open_error()], "path": target, "items_written": 0}
	f.store_string(JSON.stringify(doc, "  ") + "\n")
	f.flush()
	f.close()
	_members_cache.clear()
	_members_cache_order.clear()
	return {"ok": true, "error": "", "path": target, "items_written": items.size()}

static func catalog_item(prices: Dictionary, key: String, fallback_key: String = "") -> Dictionary:
	## Resolves one catalog entry: {key, price, unit, label, found}.
	var items: Dictionary = prices.get("items", {})
	if items.has(key):
		var it: Dictionary = items[key]
		return {
			"key": key,
			"price": float(it.get("price", 0.0)),
			"unit": str(it.get("unit", "")),
			"label": str(it.get("label", key)),
			"found": true,
		}
	if fallback_key != "" and items.has(fallback_key):
		var fb: Dictionary = items[fallback_key]
		return {
			"key": fallback_key,
			"price": float(fb.get("price", 0.0)),
			"unit": str(fb.get("unit", "")),
			"label": str(fb.get("label", fallback_key)),
			"found": true,
		}
	return {"key": key, "price": 0.0, "unit": "", "label": key, "found": false}

# ---------------------------------------------------------------------------
# Number helpers
# ---------------------------------------------------------------------------

static func _round2(v: float) -> float:
	return snappedf(v, 0.01)

static func _round3(v: float) -> float:
	return snappedf(v, 0.001)

static func _round4(v: float) -> float:
	return snappedf(v, 0.0001)

static func stock_length_ft(length_m: float) -> int:
	## Even-foot stock length for a cut length: 8 to 24 ft. Longer cuts use 24 ft stock pieces
	## (the piece count is handled in _stock_plan).
	var feet: float = maxf(0.0, length_m) / 0.3048
	var even_ft: int = int(ceil((feet - 0.0005) / float(STOCK_STEP_FT))) * STOCK_STEP_FT
	if even_ft < STOCK_MIN_FT:
		even_ft = STOCK_MIN_FT
	if even_ft > STOCK_MAX_FT:
		even_ft = STOCK_MAX_FT
	return even_ft

static func _stock_plan(length_m: float) -> Dictionary:
	## {stock_ft: int, pieces: int} for one cut member. Cuts longer than 24 ft need
	## ceil(length_ft / 24) stock pieces.
	var feet: float = maxf(0.0, length_m) / 0.3048
	if feet > float(STOCK_MAX_FT) + 0.0005:
		return {"stock_ft": STOCK_MAX_FT, "pieces": int(ceil(feet / float(STOCK_MAX_FT) - 1e-6))}
	return {"stock_ft": stock_length_ft(length_m), "pieces": 1}

static func _qty_with_waste(qty: float, unit: String, waste_pct: float) -> float:
	var raw: float = maxf(0.0, qty) * (1.0 + maxf(0.0, waste_pct) / 100.0)
	match unit:
		"pcs", "sheet", "each":
			return float(ceili(raw - 1e-6))
		"yd3":
			return _round3(raw)
		"sqft", "m", "square":
			return _round2(raw)
		_:
			return _round3(raw)

static func format_money(amount: float, currency: String = "USD") -> String:
	## "$12,345.67" for USD, "EUR 1234.56" style for other currencies.
	var neg: bool = amount < 0.0
	var cents: int = int(round(absf(amount) * 100.0))
	var whole: int = cents / 100
	var frac: int = cents % 100
	var digits: String = str(whole)
	var out: String = ""
	var count: int = 0
	for i in range(digits.length() - 1, -1, -1):
		out = digits[i] + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = "," + out
	var body: String = "%s.%02d" % [out, frac]
	var sign_str: String = "-" if neg else ""
	if currency == "USD":
		return "%s$%s" % [sign_str, body]
	return "%s%s %s" % [sign_str, currency, body]

static func format_qty(qty: float, unit: String) -> String:
	## "108 pcs", "42 sheets", "2,430.5 sqft".
	match unit:
		"pcs", "sheet", "each":
			var n: int = int(round(qty))
			return "%s %s" % [str(n), unit]
		"sqft", "yd3", "square", "m", "bf":
			return "%s %s" % [_comma_float(qty), unit]
		_:
			return "%s %s" % [str(qty), unit]

static func _comma_float(v: float) -> String:
	var text: String = "%.2f" % v
	var parts: PackedStringArray = text.split(".")
	var whole: String = parts[0]
	var neg: bool = whole.begins_with("-")
	if neg:
		whole = whole.substr(1)
	var out: String = ""
	var count: int = 0
	for i in range(whole.length() - 1, -1, -1):
		out = whole[i] + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = "," + out
	var frac: String = parts[1] if parts.size() > 1 else "00"
	return "%s%s.%s" % ["-" if neg else "", out, frac]

# ---------------------------------------------------------------------------
# Members
# ---------------------------------------------------------------------------

static func _members_key(project: Dictionary) -> String:
	return JSON.stringify({
		"levels": project.get("levels", []),
		"walls": project.get("walls", []),
		"openings": project.get("openings", []),
		"decks": project.get("decks", []),
		"roofs": project.get("roofs", []),
		"stairs": project.get("stairs", []),
		"mepNodes": project.get("mepNodes", []),
		"mepRuns": project.get("mepRuns", []),
	})

static func members_for(project: Dictionary, opts: Dictionary = {}) -> Array:
	## Deterministic `members` for the project, built offscreen by the real structure builder and
	## memoised by the geometry inputs. Never cached when opts.bypass_cache is true.
	var key: String = _members_key(project)
	if not bool(opts.get("bypass_cache", false)) and _members_cache.has(key):
		return (_members_cache[key] as Array).duplicate(true)
	var parent := Node3D.new()
	var session: HWStructureBuilder = StructureBuilder.begin(parent, project, {})
	var res: Dictionary = session.last_result()
	var members: Array = []
	if res.get("members", null) is Array:
		members = (res["members"] as Array).duplicate(true)
	session.dispose()
	parent.free()
	if not bool(opts.get("bypass_cache", false)):
		if _members_cache_order.size() >= MAX_MEMBER_CACHE:
			var oldest: String = _members_cache_order.pop_front()
			_members_cache.erase(oldest)
		_members_cache[key] = members.duplicate(true)
		_members_cache_order.append(key)
	return members

# ---------------------------------------------------------------------------
# Geometry helpers
# ---------------------------------------------------------------------------

static func _wall_opening_area(project: Dictionary, wall: Dictionary) -> float:
	## Opening area clipped to the wall height (gable openings above the top plate count 0).
	var wid: String = str(wall.get("id", ""))
	var wall_h: float = float(wall.get("height", 3.0))
	var area: float = 0.0
	for o in project.get("openings", []):
		if not (o is Dictionary):
			continue
		if str((o as Dictionary).get("wallId", "")) != wid:
			continue
		var sill: float = maxf(0.0, float((o as Dictionary).get("sill", 0.0)))
		if sill >= wall_h - 0.001:
			continue
		var ow: float = maxf(0.0, float((o as Dictionary).get("width", 0.0)))
		var oh: float = clampf(float((o as Dictionary).get("height", 0.0)), 0.0, wall_h - sill)
		area += ow * oh
	return area

static func _roof_metrics(project: Dictionary) -> Dictionary:
	## Roof areas from HWRoofSolver for all roof records of the project (gable, shed, hip,
	## intersecting valley roofs and dormers, with overhang). panel_m2 is the sum of the roof
	## facet areas; ceiling_m2 is the sum of the inner ceiling planes (drywall / ceiling finish).
	## Returns {} when the project has no roof. When the solver produces no facets (for example
	## an unsupported roof type), the legacy two-plane gable estimate of the first roof record
	## is used and the result is marked source "fallback".
	var ext: Rect2 = Geometry.exterior_bounds(project)
	var plan_m2: float = ext.size.x * ext.size.y
	var first_roof: Dictionary = {}
	for rv in project.get("roofs", []):
		if rv is Dictionary:
			first_roof = rv
			break
	if first_roof.is_empty():
		return {}
	var res: Dictionary = RoofSolver.solve_all(project, {})
	var facets: Array = res.get("facets", [])
	if facets.is_empty():
		var m: Dictionary = RoofBuilder.roof_metrics(project, first_roof)
		var half: float = float(m["halfDepth"])
		var slope: float = float(m["slope"])
		var overhang: float = float(first_roof.get("overhang", 0.62))
		var go: float = float(first_roof.get("gableOverhang", 0.46))
		var run: float = half + overhang
		var slen: float = sqrt(run * run + (slope * run) * (slope * run))
		var rlen: float = ext.size.x + go * 2.0
		var inlen: float = maxf(0.0, ext.size.x - 0.26)
		var inslope: float = sqrt(half * half + (slope * half) * (slope * half))
		return {
			"roof": first_roof,
			"panel_m2": rlen * slen * 2.0,
			"slope_len_m": slen,
			"roof_len_x_m": rlen,
			"ceiling_m2": inlen * inslope * 2.0,
			"plan_m2": plan_m2,
			"source": "fallback",
		}
	return {
		"roof": first_roof,
		"panel_m2": float(res.get("area_m2", 0.0)),
		"slope_len_m": 0.0,
		"roof_len_x_m": 0.0,
		"ceiling_m2": float(res.get("ceiling_area_m2", 0.0)),
		"plan_m2": plan_m2,
		"source": "solver",
		"roof_type": str(res.get("type", "")),
	}

static func _run_length_m(run: Dictionary) -> float:
	var pts: Array = run.get("points", [])
	var total: float = 0.0
	for i in range(pts.size() - 1):
		var a: Variant = pts[i]
		var b: Variant = pts[i + 1]
		if not (a is Array) or not (b is Array):
			continue
		if (a as Array).size() < 2 or (b as Array).size() < 2:
			continue
		var va := Vector2(float((a as Array)[0]), float((a as Array)[1]))
		var vb := Vector2(float((b as Array)[0]), float((b as Array)[1]))
		total += va.distance_to(vb)
	return total

# ---------------------------------------------------------------------------
# Takeoff
# ---------------------------------------------------------------------------

static func _base_section(key: String, group: String, label: String, qty: float, unit: String, waste_pct: float, unit_price: float, price_key: String, catalog_unit: String, extra: Dictionary = {}) -> Dictionary:
	var qw: float = _qty_with_waste(qty, unit, waste_pct)
	var q: float = _round3(qty) if unit == "yd3" else (_round2(qty) if unit in ["sqft", "m", "square"] else qty)
	var members_list: Array = extra.get("members", [])
	var level_ids: Array = extra.get("level_ids", [])
	members_list.sort()
	level_ids.sort()
	return {
		"key": key,
		"group": group,
		"label": label,
		"member": str(extra.get("member", "")),
		"members": members_list,
		"nominal": str(extra.get("nominal", "")),
		"length_m": _round4(float(extra.get("length_m", 0.0))),
		"stock_length_ft": float(extra.get("stock_length_ft", 0.0)),
		"cuts": int(extra.get("cuts", 0)),
		"note": str(extra.get("note", "")),
		"qty": q,
		"unit": unit,
		"waste_pct": _round2(waste_pct),
		"qty_with_waste": qw,
		"unit_price": _round4(unit_price),
		"price_key": price_key,
		"catalog_unit": catalog_unit,
		"line_total": _round2(qw * unit_price),
		"level_ids": level_ids,
	}

static func compute(project: Dictionary, opts: Dictionary = {}) -> Dictionary:
	## Computes the full takeoff: {sections, totals, meta}.
	## opts: waste_pct (7), sheet_waste_pct (10), members (Array, optional pre-built members),
	##       prices (catalog Dictionary), override_path (String), use_user_prices (true),
	##       bypass_cache (false).
	var waste: float = maxf(0.0, float(opts.get("waste_pct", DEFAULT_LUMBER_WASTE_PCT)))
	var sheet_waste: float = maxf(0.0, float(opts.get("sheet_waste_pct", DEFAULT_SHEET_WASTE_PCT)))
	var members: Array = []
	if opts.get("members", null) is Array:
		members = opts["members"]
	else:
		members = members_for(project, {"bypass_cache": bool(opts.get("bypass_cache", false))})
	var prices: Dictionary = {}
	if opts.get("prices", null) is Dictionary:
		prices = opts["prices"]
	elif bool(opts.get("use_user_prices", true)):
		prices = load_prices(str(opts.get("override_path", "")))
	else:
		prices = load_default_prices()
	var currency: String = str(prices.get("currency", "USD"))

	var by_group: Dictionary = {}
	for g in GROUP_ORDER:
		by_group[g] = []

	# --- Lumber ---------------------------------------------------------------
	var lumber_acc: Dictionary = {}
	var board_feet_total: float = 0.0
	var concrete_m3: Dictionary = {"slab": 0.0, "footing": 0.0, "pier": 0.0, "other": 0.0}
	var concrete_counts: Dictionary = {"slab": 0, "footing": 0, "pier": 0, "other": 0}
	var pier_count: int = 0
	var has_studs: bool = false
	for mv in members:
		if not (mv is Dictionary):
			continue
		var m: Dictionary = mv
		var material: String = str(m.get("material", "lumber"))
		if material == "concrete":
			var ck: String = str(m.get("member", "other"))
			if not concrete_m3.has(ck):
				ck = "other"
			concrete_m3[ck] = float(concrete_m3[ck]) + maxf(0.0, float(m.get("volume_m3", 0.0)))
			concrete_counts[ck] = int(concrete_counts[ck]) + 1
			if ck == "pier":
				pier_count += 1
			continue
		if material != "lumber":
			continue
		var member: String = str(m.get("member", "member"))
		if member == "stud":
			has_studs = true
		board_feet_total += maxf(0.0, float(m.get("board_feet", 0.0)))
		var nominal: String = str(m.get("nominal", "2x4"))
		if not MemberLog.LUMBER.has(nominal):
			nominal = "2x4"
		var length_m: float = maxf(0.0, float(m.get("length_m", 0.0)))
		var plan: Dictionary = _stock_plan(length_m)
		var stock_ft: int = int(plan["stock_ft"])
		var line_key: String = "%s@%dft" % [nominal, stock_ft]
		if not lumber_acc.has(line_key):
			lumber_acc[line_key] = {
				"nominal": nominal, "stock_ft": stock_ft, "qty": 0, "cuts": 0, "members": {}, "level_ids": {},
			}
		var acc: Dictionary = lumber_acc[line_key]
		acc["qty"] = int(acc["qty"]) + int(plan["pieces"])
		acc["cuts"] = int(acc["cuts"]) + 1
		var mm: Dictionary = acc["members"]
		mm[member] = int(mm.get(member, 0)) + 1
		var lid: String = str(m.get("levelId", ""))
		if lid != "":
			var ll: Dictionary = acc["level_ids"]
			ll[lid] = true
	var lumber_keys: Array = lumber_acc.keys()
	lumber_keys.sort_custom(func(a: String, b: String) -> bool:
		var da: Dictionary = lumber_acc[a]
		var db: Dictionary = lumber_acc[b]
		var ia: int = NOMINAL_ORDER.find(str(da["nominal"]))
		var ib: int = NOMINAL_ORDER.find(str(db["nominal"]))
		if ia < 0:
			ia = NOMINAL_ORDER.size()
		if ib < 0:
			ib = NOMINAL_ORDER.size()
		if ia != ib:
			return ia < ib
		return int(da["stock_ft"]) < int(db["stock_ft"])
	)
	for lk in lumber_keys:
		var acc2: Dictionary = lumber_acc[lk]
		var nominal2: String = str(acc2["nominal"])
		var stock_ft2: int = int(acc2["stock_ft"])
		var spec: Dictionary = MemberLog.LUMBER[nominal2]
		var bf_per_piece: float = float(spec["thickness_in"]) * float(spec["width_in"]) * float(stock_ft2) / 12.0
		var price_key: String = "lumber.%s" % nominal2
		var cat: Dictionary = catalog_item(prices, price_key)
		var unit_price: float = _round2(float(cat["price"]) * bf_per_piece)
		var kinds: Array = (acc2["members"] as Dictionary).keys()
		kinds.sort()
		var names: Array = []
		for k in kinds:
			names.append("%s x%d" % [str(k), int(acc2["members"][k])])
		var label: String = "%s · %d ft stock (%s)" % [nominal2, stock_ft2, ", ".join(names)]
		var cut_note: String = ""
		if int(acc2["qty"]) > int(acc2["cuts"]):
			cut_note = "; %d cuts from stock" % int(acc2["cuts"])
		(by_group["lumber"] as Array).append(_base_section(
			"lumber.%s@%dft" % [nominal2, stock_ft2], "lumber", label,
			float(acc2["qty"]), "pcs", waste, unit_price, price_key, str(cat.get("unit", "bf")),
			{
				"member": str(kinds[0]) if not kinds.is_empty() else "lumber",
				"members": kinds,
				"nominal": nominal2,
				"length_m": float(stock_ft2) * 0.3048,
				"stock_length_ft": float(stock_ft2),
				"cuts": int(acc2["cuts"]),
				"note": cut_note,
				"level_ids": (acc2["level_ids"] as Dictionary).keys(),
			}
		))

	# --- Geometry-derived quantities -----------------------------------------
	var walls: Array = project.get("walls", [])
	var ext: Rect2 = Geometry.exterior_bounds(project)
	var roof_info: Dictionary = _roof_metrics(project)
	var exterior_wall_area: float = 0.0
	var ext_wall_count: int = 0
	var drywall_m2: float = 0.0
	var wall_len_total: float = 0.0
	for wv in walls:
		if not (wv is Dictionary):
			continue
		var w: Dictionary = wv
		if not Geometry.is_orthogonal(w):
			continue
		var wlen: float = Geometry.wall_len(w)
		var wh: float = float(w.get("height", 3.0))
		var net: float = maxf(0.0, wlen * wh - _wall_opening_area(project, w))
		var is_ext: bool = str(w.get("kind", "interior")) == "exterior"
		if is_ext:
			exterior_wall_area += net
			ext_wall_count += 1
			wall_len_total += wlen
			drywall_m2 += net
		else:
			drywall_m2 += net * 2.0
			wall_len_total += wlen
	var ceiling_m2: float = float(roof_info.get("ceiling_m2", 0.0))
	drywall_m2 += ceiling_m2
	var all_levels: Array = []
	for lv in project.get("levels", []):
		if lv is Dictionary and str((lv as Dictionary).get("id", "")) != "":
			all_levels.append(str((lv as Dictionary)["id"]))

	# Sheet goods.
	var wall_sheathing_area: float = exterior_wall_area
	var wall_sheets: float = ceil((wall_sheathing_area - 1e-9) / SHEET_M2) if wall_sheathing_area > 1e-6 else 0.0
	var roof_area: float = float(roof_info.get("panel_m2", 0.0))
	var roof_sheets: float = ceil((roof_area - 1e-9) / SHEET_M2) if roof_area > 1e-6 else 0.0
	var inner: Rect2 = ext.grow(-0.16)
	var subfloor_area: float = maxf(0.0, inner.size.x) * maxf(0.0, inner.size.y)
	var subfloor_sheets: float = ceil((subfloor_area - 1e-9) / SHEET_M2) if subfloor_area > 1e-6 else 0.0
	var roofing_squares: float = roof_area / ROOFING_SQUARE_M2

	if wall_sheets > 0.0:
		var c1: Dictionary = catalog_item(prices, "sheet.sheathing_wall")
		(by_group["sheet"] as Array).append(_base_section(
			"sheet.sheathing_wall", "sheet", "Wall sheathing · 7/16 in OSB 4x8 (exterior walls, outside face)",
			wall_sheets, "sheet", sheet_waste, float(c1["price"]), "sheet.sheathing_wall", str(c1.get("unit", "sheet")),
			{"member": "sheathing", "level_ids": all_levels}
		))
	if roof_sheets > 0.0:
		var c2: Dictionary = catalog_item(prices, "sheet.sheathing_roof")
		(by_group["sheet"] as Array).append(_base_section(
			"sheet.sheathing_roof", "sheet", "Roof sheathing · 5/8 in OSB 4x8 (roof planes, with overhang)",
			roof_sheets, "sheet", sheet_waste, float(c2["price"]), "sheet.sheathing_roof", str(c2.get("unit", "sheet")),
			{"member": "sheathing", "level_ids": all_levels}
		))
	if subfloor_sheets > 0.0:
		var c3: Dictionary = catalog_item(prices, "sheet.subfloor")
		(by_group["sheet"] as Array).append(_base_section(
			"sheet.subfloor", "sheet", "Subfloor · 3/4 in T&G 4x8 (inside exterior walls)",
			subfloor_sheets, "sheet", sheet_waste, float(c3["price"]), "sheet.subfloor", str(c3.get("unit", "sheet")),
			{"member": "subfloor", "level_ids": all_levels}
		))
	if roofing_squares > 0.0:
		var c4: Dictionary = catalog_item(prices, "sheet.roofing")
		(by_group["sheet"] as Array).append(_base_section(
			"sheet.roofing", "sheet", "Standing-seam roofing (roof area in squares, 100 sq ft each)",
			_round2(roofing_squares), "square", sheet_waste, float(c4["price"]), "sheet.roofing", str(c4.get("unit", "square")),
			{"member": "roofing", "level_ids": all_levels}
		))

	# Finishes.
	if drywall_m2 > 1e-6:
		var cd: Dictionary = catalog_item(prices, "finish.drywall")
		var drywall_sqft: float = drywall_m2 * SQFT_PER_M2
		(by_group["finish"] as Array).append(_base_section(
			"finish.drywall", "finish", "Drywall · walls (net of openings) and gable ceiling",
			_round2(drywall_sqft), "sqft", sheet_waste, float(cd["price"]), "finish.drywall", str(cd.get("unit", "sqft")),
			{"member": "drywall", "level_ids": all_levels}
		))
	var comp: Dictionary = Geometry.compute_rooms(project)
	var floor_by_mat: Dictionary = {}
	for rv in comp.get("rooms", []):
		if not (rv is Dictionary):
			continue
		var r: Dictionary = rv
		var fm: String = str(r.get("floorMaterial", "oak-floor"))
		floor_by_mat[fm] = float(floor_by_mat.get(fm, 0.0)) + maxf(0.0, float(r.get("areaM2", 0.0)))
	var floor_mats: Array = floor_by_mat.keys()
	floor_mats.sort()
	for fm2 in floor_mats:
		var mat_name: String = str(fm2)
		var area_sqft: float = float(floor_by_mat[fm2]) * SQFT_PER_M2
		if area_sqft <= 1e-6:
			continue
		var cf: Dictionary = catalog_item(prices, "finish.flooring.%s" % mat_name, "finish.flooring")
		(by_group["finish"] as Array).append(_base_section(
			"finish.flooring.%s" % mat_name, "finish", "Flooring · %s" % mat_name.replace("-", " "),
			_round2(area_sqft), "sqft", sheet_waste, float(cf["price"]), str(cf["key"]), str(cf.get("unit", "sqft")),
			{"member": "flooring", "level_ids": all_levels}
		))

	# Site and foundation.
	var cc: Dictionary = catalog_item(prices, "site.concrete")
	var concrete_specs: Array = [
		["slab", "site.concrete.slab", "Concrete slab on grade"],
		["footing", "site.concrete.footing", "Concrete perimeter strip footings"],
		["pier", "site.concrete.pier", "Concrete deck piers"],
		["other", "site.concrete.other", "Concrete (other)"],
	]
	for specv in concrete_specs:
		var spec2: Array = specv
		var kind: String = str(spec2[0])
		var vol_m3: float = float(concrete_m3[kind])
		if vol_m3 <= 1e-6:
			continue
		var yd3: float = vol_m3 * M3_TO_YD3
		var cnt: int = int(concrete_counts[kind])
		var label: String = str(spec2[2])
		if kind == "pier":
			label = "%s (%d piers)" % [label, cnt]
		(by_group["site"] as Array).append(_base_section(
			str(spec2[1]), "site", label,
			_round3(yd3), "yd3", 0.0, float(cc["price"]), "site.concrete", str(cc.get("unit", "yd3")),
			{"member": kind, "level_ids": all_levels}
		))
	var perimeter: float = 2.0 * (ext.size.x + ext.size.y)
	if perimeter > 1e-6:
		var cr: Dictionary = catalog_item(prices, "site.rebar")
		var sticks: float = ceil((2.0 * perimeter) / REBAR_STICK_M - 1e-6) + float(pier_count)
		var rebar_label: String = "Rebar · #4, 10 ft sticks (2 bars along perimeter footings + 1 per pier)"
		(by_group["site"] as Array).append(_base_section(
			"site.rebar", "site", rebar_label,
			sticks, "pcs", REBAR_WASTE_PCT, float(cr["price"]), "site.rebar", str(cr.get("unit", "pcs")),
			{"member": "rebar", "level_ids": all_levels}
		))
	if pier_count > 0:
		var cp: Dictionary = catalog_item(prices, "site.pier")
		(by_group["site"] as Array).append(_base_section(
			"site.pier", "site", "Deck piers · count (concrete priced above)",
			float(pier_count), "each", 0.0, float(cp["price"]), "site.pier", str(cp.get("unit", "each")),
			{"member": "pier", "level_ids": all_levels}
		))

	# MEP (estimates from project mepRuns; electrical wire comes from the circuit summary,
	# which counts 3 conductors per wire run just like WIRE_PER_RUN, grouped by circuit).
	var wire_m: float = 0.0
	var pipe_m: float = 0.0
	var duct_m: float = 0.0
	for runv in project.get("mepRuns", []):
		if not (runv is Dictionary):
			continue
		var run: Dictionary = runv
		var rlen: float = _run_length_m(run)
		if rlen <= 0.0:
			continue
		var system: String = str(run.get("system", ""))
		if system == "plumbing":
			pipe_m += rlen
		elif system == "hvac":
			duct_m += rlen
	var elec_summary: Dictionary = MEPBuilder.electrical_summary(project)
	wire_m = float(elec_summary.get("total_wire_m", 0.0))
	if wire_m > 1e-6:
		var cw: Dictionary = catalog_item(prices, "mep.wire")
		(by_group["mep"] as Array).append(_base_section(
			"mep.wire", "mep", "Electrical wire · plan run length × 3 conductors (estimate)",
			_round2(wire_m), "m", MEP_WASTE_PCT, float(cw["price"]), "mep.wire", str(cw.get("unit", "m")),
			{"member": "wire", "level_ids": all_levels}
		))
	if pipe_m > 1e-6:
		var cpi: Dictionary = catalog_item(prices, "mep.pipe")
		(by_group["mep"] as Array).append(_base_section(
			"mep.pipe", "mep", "Plumbing pipe · plan run length (estimate)",
			_round2(pipe_m), "m", MEP_WASTE_PCT, float(cpi["price"]), "mep.pipe", str(cpi.get("unit", "m")),
			{"member": "pipe", "level_ids": all_levels}
		))
	if duct_m > 1e-6:
		var cdu: Dictionary = catalog_item(prices, "mep.duct")
		(by_group["mep"] as Array).append(_base_section(
			"mep.duct", "mep", "HVAC duct · plan run length (estimate)",
			_round2(duct_m), "m", MEP_WASTE_PCT, float(cdu["price"]), "mep.duct", str(cdu.get("unit", "m")),
			{"member": "duct", "level_ids": all_levels}
		))

	# --- Assemble -------------------------------------------------------------
	var sections: Array = []
	var totals_by_group: Dictionary = {}
	var total_cost: float = 0.0
	for g in GROUP_ORDER:
		var gsum: float = 0.0
		for sv in by_group[g]:
			var sec: Dictionary = sv
			gsum += float(sec["line_total"])
			sections.append(sec)
		gsum = _round2(gsum)
		totals_by_group[g] = gsum
		total_cost += gsum
	var currency_out: String = currency if currency != "" else "USD"
	return {
		"sections": sections,
		"totals": {
			"cost": _round2(total_cost),
			"by_group": totals_by_group,
			"currency": currency_out,
		},
		"meta": {
			"schema": TAKEOFF_SCHEMA,
			"generated_from": "structure_builder.members + project geometry",
			"member_count": members.size(),
			"board_feet": _round2(board_feet_total),
			"concrete_m3": _round3(float(concrete_m3["slab"]) + float(concrete_m3["footing"]) + float(concrete_m3["pier"]) + float(concrete_m3["other"])),
			"stud_oc_mm": STUD_OC_MM if has_studs else 0.0,
			"pier_count": pier_count,
			"waste_pct": _round2(waste),
			"sheet_waste_pct": _round2(sheet_waste),
			"currency": currency_out,
			"section_count": sections.size(),
			"prices_override_path": str(prices.get("override_path", "")),
			"prices_warning": str(prices.get("warning", "")),
			"wall_area_m2": _round2(exterior_wall_area),
			"roof_area_m2": _round2(roof_area),
			"drywall_m2": _round2(drywall_m2),
			"floor_area_m2": _round2(float(comp.get("totalAreaM2", 0.0))),
		},
	}

# ---------------------------------------------------------------------------
# Diff and exports
# ---------------------------------------------------------------------------

static func diff(previous: Dictionary, current: Dictionary) -> Dictionary:
	## Compares two takeoff results: {cost_delta, currency, qty_deltas: Array, changed: bool}.
	var prev_total: float = float(previous.get("totals", {}).get("cost", 0.0))
	var cur_total: float = float(current.get("totals", {}).get("cost", 0.0))
	var prev_map: Dictionary = {}
	for sv in previous.get("sections", []):
		if sv is Dictionary:
			prev_map[str((sv as Dictionary).get("key", ""))] = sv
	var cur_map: Dictionary = {}
	for sv2 in current.get("sections", []):
		if sv2 is Dictionary:
			cur_map[str((sv2 as Dictionary).get("key", ""))] = sv2
	var keys: Array = []
	for k in cur_map.keys():
		keys.append(str(k))
	for k2 in prev_map.keys():
		if not cur_map.has(str(k2)):
			keys.append(str(k2))
	keys.sort()
	var deltas: Array = []
	for kv in keys:
		var key: String = str(kv)
		var cur: Dictionary = cur_map.get(key, {})
		var prev: Dictionary = prev_map.get(key, {})
		var qty_now: float = float(cur.get("qty_with_waste", 0.0))
		var qty_prev: float = float(prev.get("qty_with_waste", 0.0))
		var cost_now: float = float(cur.get("line_total", 0.0))
		var cost_prev: float = float(prev.get("line_total", 0.0))
		if absf(qty_now - qty_prev) < 1e-6 and absf(cost_now - cost_prev) < 0.005:
			continue
		var src: Dictionary = cur if not cur.is_empty() else prev
		deltas.append({
			"key": key,
			"label": str(src.get("label", key)),
			"unit": str(src.get("unit", "")),
			"qty_prev": qty_prev,
			"qty": qty_now,
			"delta_qty": _round3(qty_now - qty_prev),
			"prev_line_total": cost_prev,
			"line_total": cost_now,
			"delta_cost": _round2(cost_now - cost_prev),
			"added": prev.is_empty() and not cur.is_empty(),
			"removed": cur.is_empty() and not prev.is_empty(),
		})
	var cost_delta: float = _round2(cur_total - prev_total)
	return {
		"cost_delta": cost_delta,
		"currency": str(current.get("totals", {}).get("currency", "USD")),
		"qty_deltas": deltas,
		"changed": absf(cost_delta) >= 0.005 or not deltas.is_empty(),
	}

const CSV_COLUMNS: Array[String] = [
	"group", "key", "label", "member", "nominal", "length_m", "stock_length_ft",
	"qty", "unit", "waste_pct", "qty_with_waste", "unit_price", "line_total", "level_ids",
]

static func _csv_cell(value: String) -> String:
	var needs_quote: bool = value.contains(",") or value.contains("\"") or value.contains("\n")
	if not needs_quote:
		return value
	return "\"" + value.replace("\"", "\"\"") + "\""

static func _num_text(v: float) -> String:
	if absf(v - round(v)) < 0.000001:
		return str(int(round(v)))
	return "%.3f" % v

static func to_csv(takeoff: Dictionary) -> String:
	## One row per line item, then a blank line, group totals, and a grand total row.
	var lines: PackedStringArray = PackedStringArray()
	lines.append(",".join(CSV_COLUMNS))
	for sv in takeoff.get("sections", []):
		if not (sv is Dictionary):
			continue
		var s: Dictionary = sv
		var row: Array[String] = [
			str(s.get("group", "")),
			str(s.get("key", "")),
			_csv_cell(str(s.get("label", ""))),
			str(s.get("member", "")),
			str(s.get("nominal", "")),
			_num_text(float(s.get("length_m", 0.0))),
			_num_text(float(s.get("stock_length_ft", 0.0))),
			_num_text(float(s.get("qty", 0.0))),
			str(s.get("unit", "")),
			_num_text(float(s.get("waste_pct", 0.0))),
			_num_text(float(s.get("qty_with_waste", 0.0))),
			_num_text(float(s.get("unit_price", 0.0))),
			_num_text(float(s.get("line_total", 0.0))),
			" ".join(PackedStringArray(s.get("level_ids", []))),
		]
		lines.append(",".join(row))
	lines.append("")
	var totals: Dictionary = takeoff.get("totals", {})
	var currency: String = str(totals.get("currency", "USD"))
	var by_group: Dictionary = totals.get("by_group", {})
	for g in GROUP_ORDER:
		var grow: Array[String] = ["group_total", g, str(GROUP_LABELS.get(g, g)), "", "", "", "", "", "", "", "", "", _num_text(float(by_group.get(g, 0.0))), ""]
		lines.append(",".join(grow))
	var trow: Array[String] = ["grand_total", currency, "", "", "", "", "", "", "", "", "", "", _num_text(float(totals.get("cost", 0.0))), ""]
	lines.append(",".join(trow))
	return "\n".join(lines) + "\n"

static func to_json(takeoff: Dictionary) -> String:
	return JSON.stringify(takeoff, "  ") + "\n"

static func default_export_path(kind: String) -> String:
	## user://exports/takeoff-<date>-<time>.<ext>; kind is "csv" or "json".
	var stamp: String = Time.get_datetime_string_from_system(false, true)
	stamp = stamp.replace(":", "").replace("-", "").replace("T", "-").replace(" ", "-")
	var ext: String = kind.to_lower()
	if ext != "csv" and ext != "json":
		ext = "csv"
	return "user://exports/takeoff-%s.%s" % [stamp, ext]

static func _write_text(path: String, text: String) -> Dictionary:
	var target: String = path.strip_edges()
	if target == "":
		return {"ok": false, "error": "No export path was given.", "path": target, "bytes": 0}
	if target.begins_with("res://"):
		return {"ok": false, "error": "Refusing to export inside the app folder (res://).", "path": target, "bytes": 0}
	var abs_path: String = target
	if target.begins_with("user://") or target.begins_with("res://"):
		abs_path = ProjectSettings.globalize_path(target)
	var dir_abs: String = abs_path.get_base_dir()
	if dir_abs != "" and not DirAccess.dir_exists_absolute(dir_abs):
		DirAccess.make_dir_recursive_absolute(dir_abs)
	var f: FileAccess = FileAccess.open(abs_path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "error": "Could not write %s (error %d)." % [target, FileAccess.get_open_error()], "path": target, "bytes": 0}
	f.store_string(text)
	f.flush()
	f.close()
	return {"ok": true, "error": "", "path": target, "bytes": text.to_utf8_buffer().size()}

static func export_csv(takeoff: Dictionary, path: String) -> Dictionary:
	## Writes the CSV. Empty path -> user://exports/takeoff-<stamp>.csv.
	var target: String = path.strip_edges()
	if target == "":
		target = default_export_path("csv")
	return _write_text(target, to_csv(takeoff))

static func export_json(takeoff: Dictionary, path: String) -> Dictionary:
	## Writes the JSON takeoff. Empty path -> user://exports/takeoff-<stamp>.json.
	var target: String = path.strip_edges()
	if target == "":
		target = default_export_path("json")
	return _write_text(target, to_json(takeoff))
