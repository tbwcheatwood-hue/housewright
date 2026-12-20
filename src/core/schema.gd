extends RefCounted
class_name HWSchema
## Shared Housewright contracts. Units are metres in the model: +X east, +Y up, +Z south.
## Vectors are stored as plain arrays ([x, z] or [x, y, z]) so project JSON stays explicit.

const SCHEMA_VERSION := 1
const APP_VERSION := "0.1.0"
const FLOOR_Y := 0.30
const DECK_Y := 0.26
const TERRAIN_Y := 0.0
const EYE_HEIGHT := 1.62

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
