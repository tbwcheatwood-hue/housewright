extends RefCounted
class_name HWCabin
## The Woodland Cabin signature demo. Everything here is ordinary project data in the
## same schema an edited project is saved with: walls, openings, rooms, furniture,
## decks, roof, cameras and site settings. Nothing about the 3D view is baked in.

const OPENING_DEFAULTS := {"swing": "north", "hinge": "start", "gable": false}

static func build() -> Dictionary:
	var p := {
		"schemaVersion": HWSchema.SCHEMA_VERSION,
		"id": "woodland-cabin",
		"name": "Woodland Cabin",
		"subtitle": "Two bedrooms · one bath · one story",
		"description": "An original cedar-clad cabin on a wooded lot. A dark standing-seam gable roof shelters an open kitchen and living room, with a broad deck facing the trees.",
		"displayUnits": "imperial",
		"builtIn": true,
		"materialTheme": "woodland_timber",
		"environmentPreset": "woodland",
		"levels": HWSchema.default_levels(),
		"stairs": [],
		"mepNodes": [],
		"mepRuns": [],
		"underlays": [],
		"walls": _walls(),
		"openings": _openings(),
		"rooms": _rooms(),
		"furniture": _furniture(),
		"decks": _decks(),
		"roofs": _roofs(),
		"cameras": _cameras(),
		"defaultCameraId": "cam-approach",
		"planCameraId": "cam-plan",
		"site": {
			"radius": 46.0,
			"treeCount": 132,
			"seed": 23,
			"clearingRadius": 11.6,
			"path": {"start": [0.4, 7.9], "end": [1.4, 24.0], "width": 1.75},
		},
	}
	# Schema v2: adds levelId to every levelled entity and the IFC entityType tag.
	return HWSchema.normalise_v2(p)

static func _walls() -> Array:
	return [
		{"id": "w-north", "name": "North wall", "a": [-6.6, -3.9], "b": [6.6, -3.9], "thickness": 0.22, "height": 3.0, "kind": "exterior", "exteriorMaterial": "cedar", "interiorMaterial": "plaster"},
		{"id": "w-east", "name": "East gable wall", "a": [6.6, -3.9], "b": [6.6, 3.9], "thickness": 0.22, "height": 3.0, "kind": "exterior", "exteriorMaterial": "cedar", "interiorMaterial": "plaster"},
		{"id": "w-south", "name": "South deck wall", "a": [-6.6, 3.9], "b": [6.6, 3.9], "thickness": 0.22, "height": 3.0, "kind": "exterior", "exteriorMaterial": "cedar", "interiorMaterial": "plaster"},
		{"id": "w-west", "name": "West wall", "a": [-6.6, 3.9], "b": [-6.6, -3.9], "thickness": 0.22, "height": 3.0, "kind": "exterior", "exteriorMaterial": "cedar", "interiorMaterial": "plaster"},
		{"id": "w-feature", "name": "Bedroom partition", "a": [-6.6, -0.75], "b": [6.6, -0.75], "thickness": 0.12, "height": 3.0, "kind": "interior", "exteriorMaterial": "plaster", "interiorMaterial": "plaster", "accent": {"side": "interior", "material": "olive-plaster", "from": 8.08, "to": 13.2}, "featured": true},
		{"id": "w-bed1-bath", "name": "Bedroom 1 / bath wall", "a": [-3.4, -3.9], "b": [-3.4, -0.75], "thickness": 0.12, "height": 3.0, "kind": "interior", "exteriorMaterial": "plaster", "interiorMaterial": "plaster"},
		{"id": "w-bath-bed2", "name": "Bath / bedroom 2 wall", "a": [-0.6, -3.9], "b": [-0.6, -0.75], "thickness": 0.12, "height": 3.0, "kind": "interior", "exteriorMaterial": "plaster", "interiorMaterial": "plaster"},
	]

static func _opening(id: String, wall_id: String, kind: String, offset: float, width: float, height: float, sill: float, extra: Dictionary = {}) -> Dictionary:
	var o := {"id": id, "wallId": wall_id, "kind": kind, "offset": offset, "width": width, "height": height, "sill": sill}
	if kind == "door":
		o["swing"] = "north"
		o["hinge"] = "start"
		o["label"] = extra.get("label", "Door")
	elif kind == "window":
		o["label"] = extra.get("label", "Window")
	elif kind == "slider":
		o["label"] = extra.get("label", "Sliding glass doors")
	else:
		o["label"] = extra.get("label", "Opening")
	for k in extra:
		o[k] = extra[k]
	return o

static func _openings() -> Array:
	return [
		# North wall, a=(-6.6,-3.9) to (6.6,-3.9).
		_opening("o-bed1-north", "w-north", "window", 1.6, 1.4, 1.35, 0.8, {"label": "Bedroom 1 north window"}),
		_opening("o-bath-north", "w-north", "window", 4.6, 0.8, 0.65, 1.45, {"label": "Bath clerestory"}),
		_opening("o-bed2-north-a", "w-north", "window", 8.3, 1.7, 1.35, 0.8, {"label": "Bedroom 2 double window"}),
		_opening("o-bed2-north-b", "w-north", "window", 11.3, 1.2, 1.35, 0.8, {"label": "Bedroom 2 east window"}),
		# East gable wall, a=(6.6,-3.9) to (6.6,3.9).
		_opening("o-bed2-east", "w-east", "window", 1.55, 1.0, 1.2, 0.85, {"label": "Bedroom 2 east window"}),
		_opening("o-gable-window", "w-east", "window", 4.8, 4.4, 2.5, 0.42, {"label": "Living gable glazing", "gable": true}),
		# South deck wall, a=(-6.6,3.9) to (6.6,3.9).
		_opening("o-kitchen-south", "w-south", "window", 1.05, 1.0, 1.05, 1.1, {"label": "Kitchen south window"}),
		_opening("o-deck-door", "w-south", "door", 5.0, 1.15, 2.3, 0.02, {"label": "Deck door", "hinge": "end"}),
		_opening("o-living-slider", "w-south", "slider", 9.4, 3.8, 2.35, 0.03, {"label": "Living room sliders"}),
		# West wall, a=(-6.6,3.9) to (-6.6,-3.9).
		_opening("o-kitchen-west", "w-west", "window", 3.0, 1.25, 1.15, 1.02, {"label": "Kitchen sink window"}),
		_opening("o-bed1-west", "w-west", "window", 6.2, 1.1, 1.25, 0.85, {"label": "Bedroom 1 west window"}),
		# Bedroom partition (the editable demo wall), a=(-6.6,-0.75) to (6.6,-0.75).
		_opening("o-bed1-door", "w-feature", "door", 1.75, 0.9, 2.1, 0.0, {"label": "Bedroom 1 door", "hinge": "start"}),
		_opening("o-bath-door", "w-feature", "door", 4.6, 0.8, 2.1, 0.0, {"label": "Bath door", "hinge": "end"}),
		_opening("o-bed2-door", "w-feature", "door", 7.45, 0.9, 2.1, 0.0, {"label": "Bedroom 2 door", "hinge": "start"}),
	]

static func _rooms() -> Array:
	return [
		{"id": "room-bed1", "name": "Bedroom 1", "seed": [-5.0, -2.3], "floorMaterial": "oak-floor"},
		{"id": "room-bath", "name": "Bath", "seed": [-2.0, -2.0], "floorMaterial": "bath-tile"},
		{"id": "room-bed2", "name": "Bedroom 2", "seed": [3.0, -2.3], "floorMaterial": "oak-floor"},
		{"id": "room-living", "name": "Kitchen & Living", "seed": [-1.5, 1.9], "floorMaterial": "oak-floor"},
	]

static func _furn(
	id: String, type: String, name: String, pos: Array, rot_deg: float,
	width: float, depth: float, height: float, material: String,
	extra: Dictionary = {}
) -> Dictionary:
	var f := {"id": id, "type": type, "name": name, "position": pos, "rotation": deg_to_rad(rot_deg), "width": width, "depth": depth, "height": height, "material": material, "elevation": 0.0}
	for k in extra:
		f[k] = extra[k]
	return f

static func _furniture() -> Array:
	var f: Array = []
	# --- Kitchen: west wall run, island, stools and pendants.
	f.append(_furn("fridge", "fridge", "Refrigerator", [-6.11, -0.15], 90, 0.88, 0.72, 2.15, "smoked-metal"))
	f.append(_furn("kitchen-sink-run", "kitchen-run", "Sink run & upper cabinets", [-6.16, 0.92], 90, 1.22, 0.64, 0.92, "oak-furniture", {"variant": "sink"}))
	f.append(_furn("range", "range", "Induction range & hood", [-6.15, 1.92], 90, 0.76, 0.66, 0.92, "smoked-metal", {"variant": "range"}))
	f.append(_furn("kitchen-base-run", "kitchen-run", "Base cabinets", [-6.16, 2.82], 90, 1.0, 0.64, 0.92, "oak-furniture", {"variant": "base"}))
	f.append(_furn("kitchen-island", "kitchen-island", "Kitchen island", [-3.80, 1.55], 90, 2.45, 0.98, 0.93, "oak-furniture", {"variant": "island", "collision": true}))
	f.append(_furn("stool-a", "stool", "Oak stool", [-2.98, 0.72], 0, 0.38, 0.36, 0.67, "oak-furniture"))
	f.append(_furn("stool-b", "stool", "Oak stool", [-2.98, 1.50], 0, 0.38, 0.36, 0.67, "oak-furniture"))
	f.append(_furn("stool-c", "stool", "Oak stool", [-2.98, 2.28], 0, 0.38, 0.36, 0.67, "oak-furniture"))
	f.append(_furn("pendant-island-a", "pendant", "Island pendant", [-3.80, 0.82], 0, 0.36, 0.36, 0.34, "smoked-metal", {"elevation": 1.94}))
	f.append(_furn("pendant-island-b", "pendant", "Island pendant", [-3.80, 1.55], 0, 0.36, 0.36, 0.34, "smoked-metal", {"elevation": 1.94}))
	f.append(_furn("pendant-island-c", "pendant", "Island pendant", [-3.80, 2.28], 0, 0.36, 0.36, 0.34, "smoked-metal", {"elevation": 1.94}))
	# --- Dining: between kitchen and living, beside the deck door.
	f.append(_furn("dining-table", "dining-table", "Oak dining table", [-1.90, 1.30], 0, 1.6, 0.88, 0.75, "oak-furniture"))
	f.append(_furn("dining-chair-n", "dining-chair", "Dining chair", [-2.25, 0.58], 0, 0.46, 0.48, 0.86, "oak-furniture"))
	f.append(_furn("dining-chair-s", "dining-chair", "Dining chair", [-2.25, 2.02], 180, 0.46, 0.48, 0.86, "oak-furniture"))
	f.append(_furn("dining-chair-e", "dining-chair", "Dining chair", [-0.82, 1.30], -90, 0.46, 0.48, 0.86, "oak-furniture"))
	f.append(_furn("pendant-dining", "pendant", "Dining pendant", [-1.90, 1.30], 0, 0.42, 0.42, 0.32, "smoked-metal", {"elevation": 2.02}))
	# --- Living: sofa faces the east gable glazing; furniture stays clear of the movable partition.
	f.append(_furn("living-rug", "rug", "Jute rug", [2.55, 1.40], 0, 3.4, 2.35, 0.012, "rug-jute", {"elevation": 0.006, "collision": false}))
	f.append(_furn("living-sofa", "sofa", "Oatmeal linen sofa", [0.95, 1.40], 90, 2.4, 0.95, 0.86, "linen", {"collision": true}))
	f.append(_furn("coffee-table", "coffee-table", "Oak coffee table", [2.55, 1.40], 0, 1.1, 0.62, 0.40, "oak-furniture"))
	f.append(_furn("table-bowl", "decor", "Ceramic bowl with pears", [2.55, 1.40], 0, 0.34, 0.34, 0.13, "ceramic", {"elevation": 0.405, "collision": false}))
	f.append(_furn("armchair-gable", "armchair", "Forest linen armchair", [4.82, 1.12], -90, 0.82, 0.84, 0.84, "linen-green", {"collision": true}))
	f.append(_furn("armchair-south", "armchair", "Forest linen armchair", [4.20, 2.86], -128, 0.82, 0.84, 0.84, "linen-green", {"collision": true}))
	f.append(_furn("side-table", "side-table", "Oak side table", [4.85, 2.05], 0, 0.46, 0.46, 0.52, "oak-furniture"))
	f.append(_furn("floor-lamp", "floor-lamp", "Smoked steel floor lamp", [0.62, 2.98], 0, 0.38, 0.38, 1.55, "smoked-metal", {"collision": true}))
	f.append(_furn("plant-living", "plant", "Fiddle-leaf fig", [5.72, 3.28], 0, 0.6, 0.6, 1.55, "terracotta", {"collision": true}))
	f.append(_furn("plant-dining", "plant", "Olive tree in ceramic pot", [-0.34, 3.42], 0, 0.5, 0.5, 1.35, "ceramic", {"collision": true}))
	# --- Bedroom 1 (north-west). Headboard against the north wall.
	f.append(_furn("bed1-rug", "rug", "Jute runner rug", [-5.0, -2.55], 0, 2.6, 2.0, 0.012, "rug-jute", {"elevation": 0.006, "collision": false}))
	f.append(_furn("bed1", "bed", "Walnut bed with linen", [-5.0, -2.55], 0, 1.65, 2.05, 0.55, "walnut", {"collision": true}))
	f.append(_furn("bed1-nightstand-a", "nightstand", "Oak nightstand", [-6.05, -3.48], 0, 0.46, 0.4, 0.5, "oak-furniture"))
	f.append(_furn("bed1-nightstand-b", "nightstand", "Oak nightstand", [-3.95, -3.48], 0, 0.46, 0.4, 0.5, "oak-furniture"))
	f.append(_furn("bed1-dresser", "dresser", "Oak dresser", [-3.75, -1.98], -90, 1.15, 0.46, 0.8, "oak-furniture", {"collision": true}))
	# --- Bath (north-centre).
	f.append(_furn("bathtub", "bathtub", "Bone ceramic tub", [-2.0, -3.36], 0, 1.65, 0.72, 0.58, "ceramic"))
	f.append(_furn("toilet", "toilet", "Toilet", [-3.0, -1.72], 90, 0.42, 0.68, 0.78, "ceramic"))
	f.append(_furn("bath-vanity", "vanity", "Oak vanity with basin", [-0.95, -2.1], -90, 1.0, 0.5, 0.86, "oak-furniture", {"collision": true}))
	# --- Bedroom 2 (north-east).
	f.append(_furn("bed2-rug", "rug", "Jute rug", [3.9, -2.55], 0, 3.0, 2.0, 0.012, "rug-jute", {"elevation": 0.006, "collision": false}))
	f.append(_furn("bed2", "bed", "Walnut bed with linen", [3.9, -2.55], 0, 1.7, 2.05, 0.55, "walnut", {"collision": true}))
	f.append(_furn("bed2-nightstand-a", "nightstand", "Oak nightstand", [2.85, -3.48], 0, 0.46, 0.4, 0.5, "oak-furniture"))
	f.append(_furn("bed2-nightstand-b", "nightstand", "Oak nightstand", [4.95, -3.48], 0, 0.46, 0.4, 0.5, "oak-furniture"))
	f.append(_furn("bed2-wardrobe", "wardrobe", "Oak wardrobe", [-0.22, -2.3], 90, 1.2, 0.58, 2.15, "oak-furniture", {"collision": true}))
	# --- Deck (south, broad, facing the trees).
	f.append(_furn("deck-table", "deck-table", "Outdoor oak table", [-2.70, 5.55], 0, 1.5, 0.8, 0.74, "oak-furniture"))
	f.append(_furn("deck-chair-w", "deck-chair", "Deck chair", [-3.50, 5.55], 90, 0.6, 0.62, 0.82, "linen-green"))
	f.append(_furn("deck-chair-e", "deck-chair", "Deck chair", [-1.90, 5.55], -90, 0.6, 0.62, 0.82, "linen-green"))
	f.append(_furn("deck-chair-n", "deck-chair", "Deck chair", [-2.70, 4.75], 0, 0.6, 0.62, 0.82, "linen-green"))
	f.append(_furn("deck-chair-s", "deck-chair", "Deck chair", [-2.70, 6.35], 180, 0.6, 0.62, 0.82, "linen-green"))
	f.append(_furn("deck-lounge-a", "deck-chair", "Deck lounge chair", [4.35, 5.25], 28, 0.62, 0.68, 0.82, "linen-green"))
	f.append(_furn("deck-lounge-b", "deck-chair", "Deck lounge chair", [5.0, 6.25], 28, 0.62, 0.68, 0.82, "linen-green"))
	f.append(_furn("deck-plant-a", "plant", "Deck planter", [5.35, 4.42], 0, 0.48, 0.48, 1.05, "terracotta", {"collision": false}))
	f.append(_furn("deck-plant-b", "plant", "Deck planter", [-4.92, 6.65], 0, 0.5, 0.5, 1.15, "terracotta", {"collision": false}))
	return f

static func _decks() -> Array:
	return [{
		"id": "deck-main",
		"name": "Deck",
		"polygon": [[-5.4, 3.9], [5.8, 3.9], [5.8, 7.2], [-5.4, 7.2]],
		"elevation": HWSchema.DECK_Y,
		"thickness": 0.14,
		"material": "deck-wood",
		"railings": [
			{"a": [-5.4, 3.91], "b": [-5.4, 7.2]},
			{"a": [-5.4, 7.2], "b": [-0.55, 7.2]},
			{"a": [1.35, 7.2], "b": [5.8, 7.2]},
			{"a": [5.8, 7.2], "b": [5.8, 3.91]},
		],
		"steps": {"x": 0.40, "z": 7.2, "width": 1.9, "count": 3, "depth": 0.32},
	}]

static func _roofs() -> Array:
	return [{
		"id": "roof-main",
		"type": "gable",
		"ridgeAxis": "x",
		"baseHeight": 3.30,
		"ridgeHeight": 5.15,
		"overhang": 0.62,
		"gableOverhang": 0.46,
		"thickness": 0.16,
		"material": "standing-seam",
		"fasciaMaterial": "charcoal-metal",
		"soffitMaterial": "cedar",
	}]

static func _cameras() -> Array:
	return [
		{"id": "cam-plan", "name": "Live model", "purpose": "The drawing-board companion view. Select an object here to highlight the same object on the plan.", "position": [-15.5, 14.2, 16.5], "target": [-0.5, 1.2, 0.6], "fov": 32.0, "mode": "orbit", "lighting": "daylight", "tags": ["plan"]},
		{"id": "cam-approach", "name": "Approach", "purpose": "First read: cedar, dark roof, deck and the path in.", "position": [-11.8, 3.4, 12.8], "target": [-0.9, 2.1, 0.8], "fov": 38.0, "mode": "orbit", "lighting": "golden", "tags": ["walkthrough", "comparison"]},
		{"id": "cam-kitchen", "name": "Kitchen", "purpose": "From the sink: island in front, living beyond, and a clear sightline to the deck sliders.", "position": [-5.6, 1.92, 3.0], "target": [4.4, 1.62, 0.8], "fov": 60.0, "mode": "walk", "lighting": "golden", "tags": ["walkthrough", "comparison"]},
		{"id": "cam-living", "name": "Living Room", "purpose": "How the living room, sliders and deck read as one continuous space.", "position": [-0.5, 1.92, 2.75], "target": [4.8, 1.55, 0.5], "fov": 58.0, "mode": "walk", "lighting": "golden", "tags": ["walkthrough", "comparison"]},
		{"id": "cam-deck", "name": "Deck", "purpose": "Golden hour from the deck. The same camera is used for the cutaway reveal and before/after comparisons.", "position": [-1.8, 2.35, 12.2], "target": [-0.3, 2.25, 1.0], "fov": 44.0, "mode": "orbit", "lighting": "golden", "tags": ["walkthrough", "comparison", "reveal"]},
		{"id": "cam-cutaway", "name": "Cutaway", "purpose": "Fixed deck camera for the section sweep. Camera and sunlight stay still while the house opens.", "position": [-1.8, 2.35, 12.2], "target": [-0.3, 2.25, 1.0], "fov": 44.0, "mode": "orbit", "lighting": "golden", "tags": ["build", "reveal", "comparison"]},
		{"id": "cam-build", "name": "Build overview", "purpose": "Three-quarter view for inspecting stages, layers and sections. The reveal uses the fixed cutaway camera instead.", "position": [-12.6, 7.4, 14.8], "target": [-0.3, 1.5, 0.6], "fov": 40.0, "mode": "orbit", "lighting": "golden", "tags": ["build", "comparison"]},
	]
