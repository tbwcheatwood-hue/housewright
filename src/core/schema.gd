extends RefCounted
class_name HWSchema
## Shared Housewright contracts. Units are metres in the model: +X east, +Y up, +Z south.
## Vectors are stored as plain arrays ([x, z] or [x, y, z]) so project JSON stays explicit.

const SCHEMA_VERSION := 2
const APP_VERSION := "0.1.0"
const FLOOR_Y := 0.30
const DECK_Y := 0.26
const TERRAIN_Y := 0.0
const EYE_HEIGHT := 1.62

# --- Schema v2: levels and typed entities.
# Level records are stored in millimetres (elevation_mm, ceiling_height_mm, floor_thickness_mm).
# Every other geometric value stays in metres.
const DEFAULT_LEVEL_ID := "main"
const FOUNDATION_TYPES := ["slab-on-grade", "pier-and-beam", "full-basement", "daylight-walkout"]
const STAIR_KINDS := ["straight", "l-shaped", "u-shaped", "winder"]
const STAIR_DIRECTIONS := ["up", "down"]
const MEP_SYSTEMS := ["electrical", "plumbing", "hvac"]
const MEP_NODE_KINDS := {
	"electrical": ["panel", "outlet", "switch", "fixture"],
	"plumbing": ["fixture", "supply", "drain", "stack", "cleanout"],
	"hvac": ["equipment", "supply-register", "return-register", "thermostat"],
}
const MEP_RUN_KINDS := {
	"electrical": ["wire-run"],
	"plumbing": ["supply-cold", "supply-hot", "drain", "vent"],
	"hvac": ["supply-duct", "return-duct"],
}
# IFC4 / OpenBIM aligned entity names. Every stored entity carries an `entityType`.
const IFC_TYPES := ["Wall", "Slab", "Window", "Door", "Opening", "Roof", "Beam", "Stair", "MEPNode", "MEPRun", "Underlay", "Space", "Furniture"]
const ENTITY_COLLECTIONS := ["walls", "openings", "rooms", "furniture", "decks", "roofs", "stairs", "mepNodes", "mepRuns", "underlays"]
# Collections whose entities live on a level (openings ride with their wall).
const LEVELED_COLLECTIONS := ["walls", "rooms", "furniture", "decks", "roofs", "stairs", "mepNodes", "mepRuns", "underlays"]
const IFC_TYPE_BY_COLLECTION := {
	"walls": "Wall",
	"decks": "Slab",
	"roofs": "Roof",
	"beams": "Beam",
	"stairs": "Stair",
	"mepNodes": "MEPNode",
	"mepRuns": "MEPRun",
	"underlays": "Underlay",
	"rooms": "Space",
	"furniture": "Furniture",
}

const STAGE_IDS := ["site", "foundation", "framing", "rough-ins", "finishes", "complete"]
const STAGE_LABELS := ["Site", "Foundation", "Framing", "Rough-ins", "Finishes", "Complete"]
const LAYER_IDS := ["site", "foundation", "framing", "services", "envelope", "finishes", "furnishings"]
const LAYER_LABELS := {
	"site": "Site",
	"foundation": "Foundation",
	"framing": "Framing",
	"services": "Services",
	"envelope": "Envelope",
	"finishes": "Finishes",
	"furnishings": "Furnishings",
}
const LAYER_COLORS := {
	"site": Color(0.39, 0.49, 0.32, 1.0),
	"foundation": Color(0.55, 0.56, 0.54, 1.0),
	"framing": Color(0.86, 0.61, 0.31, 1.0),
	"services": Color(0.31, 0.55, 0.74, 1.0),
	"envelope": Color(0.69, 0.42, 0.25, 1.0),
	"finishes": Color(0.37, 0.45, 0.31, 1.0),
	"furnishings": Color(0.74, 0.46, 0.38, 1.0),
}
const LAYER_NOTES_SHORT := {
	"site": "Ground, trees, rocks and the path. Kept separate from the house model.",
	"foundation": "Slab, footings, piers and deck posts. Illustrative sizes, modelled as simple solids.",
	"framing": "Studs, plates, joists and rafters. Illustrative light-timber framing, not engineered.",
	"services": "Generic cold water, hot water and electrical routes. Illustrative only.",
	"envelope": "Cedar siding, roof sheathing, standing-seam roof, windows and doors.",
	"finishes": "Interior linings, oak floors, ceilings, tile, trim and fixed joinery.",
	"furnishings": "Loose furniture, rugs, plants and light fittings. Easy to move or remove.",
}
const QUALITY_PRESETS := ["edit", "showcase", "capture"]
const LIGHTING_PRESETS := ["daylight", "golden", "night"]
const PHOTO_RESOLUTIONS := ["1920x1080", "2560x1440", "3840x2160"]

# Palette shared by every workspace (oatmeal paper, forest green, warm amber).
const C_PAPER := Color(0.949, 0.925, 0.875, 1.0)
const C_PAPER_DEEP := Color(0.914, 0.882, 0.82, 1.0)
const C_CARD := Color(0.973, 0.957, 0.925, 1.0)
const C_INK := Color(0.122, 0.169, 0.141, 1.0)
const C_INK_SOFT := Color(0.31, 0.36, 0.32, 1.0)
const C_MUTED := Color(0.47, 0.48, 0.43, 1.0)
const C_LINE := Color(0.82, 0.78, 0.7, 1.0)
const C_FOREST := Color(0.094, 0.133, 0.11, 1.0)
const C_FOREST_2 := Color(0.141, 0.204, 0.169, 1.0)
const C_FOREST_3 := Color(0.196, 0.282, 0.231, 1.0)
const C_MOSS := Color(0.33, 0.42, 0.33, 1.0)
const C_SAGE := Color(0.84, 0.87, 0.8, 1.0)
const C_AMBER := Color(0.83, 0.62, 0.3, 1.0)
const C_AMBER_SOFT := Color(0.95, 0.82, 0.59, 1.0)
const C_TERRACOTTA := Color(0.72, 0.36, 0.26, 1.0)
const C_WARN := Color(0.76, 0.43, 0.2, 1.0)
const C_ERROR := Color(0.7, 0.25, 0.2, 1.0)
const C_OK := Color(0.34, 0.51, 0.36, 1.0)
const C_GLASS_DARK := Color(0.055, 0.075, 0.064, 0.86)

static func v2(a) -> Vector2:
	return Vector2(float(a[0]), float(a[1]))

static func v3(a) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))

static func arr2(v: Vector2) -> Array:
	return [snappedf(v.x, 0.0001), snappedf(v.y, 0.0001)]

static func arr3(v: Vector3) -> Array:
	return [snappedf(v.x, 0.0001), snappedf(v.y, 0.0001), snappedf(v.z, 0.0001)]

# ---------------------------------------------------------------------------
# Levels (schema v2). Level records use millimetres; all other geometry uses metres.
# Stored shape: {id, name, elevation_mm, ceiling_height_mm, floor_thickness_mm, foundation_type}.
# elevation_mm is the finished floor height above world Y = 0 (negative for basements).
# ---------------------------------------------------------------------------

static func default_level() -> Dictionary:
	return {
		"id": DEFAULT_LEVEL_ID,
		"name": "Main floor",
		"elevation_mm": 300,
		"ceiling_height_mm": 2700,
		"floor_thickness_mm": 300,
		"foundation_type": "slab-on-grade",
	}

static func default_levels() -> Array:
	return [default_level()]

static func default_level_id() -> String:
	return DEFAULT_LEVEL_ID

static func make_level(id: String, name: String, elevation_mm: int = 300, ceiling_height_mm: int = 2700, floor_thickness_mm: int = 300, foundation_type: String = "slab-on-grade") -> Dictionary:
	var lid := id.strip_edges()
	if lid == "":
		lid = DEFAULT_LEVEL_ID
	var lname := name.strip_edges()
	if lname == "":
		lname = lid.capitalize()
	var ftype := foundation_type if FOUNDATION_TYPES.has(foundation_type) else "slab-on-grade"
	return {
		"id": lid,
		"name": lname,
		"elevation_mm": clampi(elevation_mm, -12000, 60000),
		"ceiling_height_mm": clampi(ceiling_height_mm, 1800, 12000),
		"floor_thickness_mm": clampi(floor_thickness_mm, 100, 1000),
		"foundation_type": ftype,
	}

static func normalise_level(level: Dictionary, fallback_id: String = "level") -> Dictionary:
	var lid := str(level.get("id", "")).strip_edges()
	if lid == "":
		lid = fallback_id
	return make_level(
		lid,
		str(level.get("name", "")),
		int(round(float(level.get("elevation_mm", 300)))),
		int(round(float(level.get("ceiling_height_mm", 2700)))),
		int(round(float(level.get("floor_thickness_mm", 300)))),
		str(level.get("foundation_type", "slab-on-grade"))
	)

static func level_by_id(project: Dictionary, id: String) -> Dictionary:
	if id == "":
		return {}
	for l in project.get("levels", []):
		if l is Dictionary and str(l.get("id", "")) == id:
			return l
	return {}

static func first_level_id(project: Dictionary) -> String:
	var levels: Array = project.get("levels", [])
	if not levels.is_empty() and levels[0] is Dictionary:
		var lid := str(levels[0].get("id", ""))
		if lid != "":
			return lid
	return DEFAULT_LEVEL_ID

static func level_elevation_m(level: Dictionary) -> float:
	## Finished floor height of the level in world metres (above terrain Y = 0).
	return float(level.get("elevation_mm", 300)) / 1000.0

static func level_ceiling_m(level: Dictionary) -> float:
	return float(level.get("ceiling_height_mm", 2700)) / 1000.0

static func level_floor_thickness_m(level: Dictionary) -> float:
	return float(level.get("floor_thickness_mm", 300)) / 1000.0

static func active_level(project: Dictionary, ui: Dictionary) -> Dictionary:
	var l := level_by_id(project, str(ui.get("activeLevelId", "")))
	if l.is_empty():
		l = level_by_id(project, first_level_id(project))
	if l.is_empty():
		l = default_level()
	return l

static func entity_level_id(project: Dictionary, collection: String, entity: Dictionary) -> String:
	## Level an entity belongs to. Openings ride with their host wall; cameras have no level.
	if collection == "cameras":
		return ""
	if collection == "openings":
		var wid := str(entity.get("wallId", ""))
		for w in project.get("walls", []):
			if w is Dictionary and str(w.get("id", "")) == wid:
				var wl := str(w.get("levelId", ""))
				return wl if wl != "" else first_level_id(project)
		return first_level_id(project)
	var lid := str(entity.get("levelId", ""))
	return lid if lid != "" else first_level_id(project)

static func entity_type_of(collection: String, entity: Dictionary) -> String:
	## IFC4 / OpenBIM aligned type name for an entity in a project collection.
	if collection == "openings":
		var kind := str(entity.get("kind", "opening"))
		if kind == "door" or kind == "slider":
			return "Door"
		if kind == "window":
			return "Window"
		return "Opening"
	if IFC_TYPE_BY_COLLECTION.has(collection):
		return str(IFC_TYPE_BY_COLLECTION[collection])
	return str(entity.get("entityType", ""))

static func tag_entity_types(project: Dictionary) -> Dictionary:
	## Writes `entityType` onto every stored entity. Returns the same dictionary.
	for key in ENTITY_COLLECTIONS:
		for e in project.get(key, []):
			if e is Dictionary:
				e["entityType"] = entity_type_of(str(key), e)
	return project

static func default_stair(id: String, level_id: String) -> Dictionary:
	## Stored stair shape. `position` is the first riser in plan metres, `rotation` the travel
	## direction in radians about Y, `run`/`rise` the total going and total rise in metres.
	## Defaults meet the IRC stair limits (see HWStairSolver): 15 risers at 180 mm, 14 treads
	## at 257 mm, 1.0 m wide. `turn` is +1 for a right-hand turn and -1 for a left-hand turn.
	return {
		"id": id,
		"name": "Stair",
		"entityType": "Stair",
		"levelId": level_id,
		"kind": "straight",
		"position": [0.0, 0.0],
		"rotation": 0.0,
		"width": 1.0,
		"run": 3.6,
		"rise": 2.7,
		"risers": 15,
		"treads": 14,
		"tread_depth": 0.2571,
		"rise_height": 0.18,
		"direction": "up",
		"landing": {"enabled": false, "width": 1.0, "depth": 1.0},
		"well": {"enabled": false, "width": 0.0},
		"handrails": true,
		"stringers": 2,
		"turn": 1,
	}

static func default_mep_node(id: String, level_id: String, system: String = "electrical") -> Dictionary:
	## Stored MEP node shape. `elevation` is metres above the level's finished floor.
	return {
		"id": id,
		"name": "MEP node",
		"entityType": "MEPNode",
		"levelId": level_id,
		"system": system,
		"kind": "",
		"position": [0.0, 0.0],
		"elevation": 0.0,
		"rotation": 0.0,
		"circuit": "",
		"load_w": 0.0,
		"notes": "",
	}

static func default_mep_run(id: String, level_id: String, system: String = "electrical") -> Dictionary:
	## Stored MEP run shape. `points` are plan points in metres; `slope` is a ratio (rise / run).
	return {
		"id": id,
		"name": "MEP run",
		"entityType": "MEPRun",
		"levelId": level_id,
		"system": system,
		"kind": "",
		"points": [],
		"elevation": 0.0,
		"diameter_mm": 0.0,
		"slope": 0.0,
		"circuit": "",
		"notes": "",
	}

static func default_underlay(id: String, level_id: String, path: String = "") -> Dictionary:
	## Stored underlay shape. `position`, `size` and `origin` are metres on the plan.
	return {
		"id": id,
		"name": path.get_file() if path != "" else "Underlay",
		"entityType": "Underlay",
		"levelId": level_id,
		"path": path,
		"position": [0.0, 0.0],
		"size": [10.0, 10.0],
		"rotation": 0.0,
		"opacity": 0.6,
		"locked": false,
		"calibrated": false,
		"scale": 1.0,
		"origin": [0.0, 0.0],
	}

static func normalise_v2(project: Dictionary) -> Dictionary:
	## Fills schema v2 structure in place on an in-memory project. Idempotent: a project that
	## already has levels, levelId and entityType is returned unchanged.
	var out: Dictionary = project
	for key in ["walls", "openings", "rooms", "furniture", "decks", "roofs", "cameras", "stairs", "mepNodes", "mepRuns", "underlays"]:
		if not out.has(key) or not (out[key] is Array):
			out[key] = []
	var levels_raw: Array = out.get("levels", [])
	var levels: Array = []
	var used_ids: Dictionary = {}
	for i in levels_raw.size():
		if not (levels_raw[i] is Dictionary):
			continue
		var fallback_id := DEFAULT_LEVEL_ID if i == 0 else "level-%d" % (i + 1)
		var lvl := normalise_level(levels_raw[i], fallback_id)
		if used_ids.has(str(lvl["id"])):
			lvl["id"] = "%s-%d" % [str(lvl["id"]), i + 1]
		used_ids[str(lvl["id"])] = true
		levels.append(lvl)
	out["levels"] = levels if not levels.is_empty() else default_levels()
	var first_id := first_level_id(out)
	for key in LEVELED_COLLECTIONS:
		for e in out[key]:
			if not (e is Dictionary):
				continue
			var lid := str(e.get("levelId", ""))
			if lid == "" or level_by_id(out, lid).is_empty():
				e["levelId"] = first_id
	for key in ENTITY_COLLECTIONS:
		for e in out[key]:
			if e is Dictionary:
				e["entityType"] = entity_type_of(str(key), e)
	return out

static func default_build() -> Dictionary:
	return {
		"stageIndex": 5.0,
		"playing": false,
		"mode": "tour",
		"layers": {"site": "show", "foundation": "show", "framing": "show", "services": "show", "envelope": "show", "finishes": "show", "furnishings": "show"},
		"isolated": "",
		"roofOff": false,
		"section": {"enabled": false, "axis": "x", "position": 9.5, "pinned": false, "reveal": 1.0},
	}

static func default_view() -> Dictionary:
	return {
		"lighting": "golden",
		"quality": "showcase",
		"effects": {"shadows": true, "ao": true, "bloom": true, "fog": true, "dof": false, "lightShafts": true, "reflections": true},
		"photoMode": false,
		"photo": {"exposure": 0.0, "fov": 50.0, "dof": false, "focusDistance": 3.2, "fStop": 2.8, "resolution": "1920x1080"},
		"cameraMode": "orbit",
		"moveSpeed": 1.0,
		"reducedMotion": false,
	}

static func default_ui() -> Dictionary:
	return {
		"activeBookmarkId": "cam-approach",
		"activeLevelId": "",
		"planTool": "select",
		"compare": false,
		"inspector": true,
		"layerNote": "",
		"legend": true,
		"menu": "",
		"photoOpen": false,
		"tourActive": false,
		"tourStep": 0,
		"tourDone": false,
		"revealPlaying": false,
		"dialog": "",
		"toast": "",
		"toastKind": "info",
		"toastAt": 0,
		"savedPath": "",
		"missingAssets": [],
	}
