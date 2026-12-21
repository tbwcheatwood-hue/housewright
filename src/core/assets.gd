extends RefCounted
class_name HWAssets
## Asset library. Kept separate from project documents: projects store material IDs and
## optional asset references. A missing ID resolves to a safe, visible fallback.

const LIBRARY_NAME := "Housewright Procedural Material Library"
const LIBRARY_VERSION := 1

# label, base colour, roughness, metallic, procedural pattern, role note.
# Every texture is generated in code; nothing is downloaded at runtime.
const MATERIALS := {
	"cedar": {"label": "Western red cedar siding", "color": Color(0.61, 0.36, 0.21), "roughness": 0.7, "metallic": 0.0, "pattern": "cedar_board", "note": "Original procedural texture · boards 140 mm"},
	"cedar-dark": {"label": "Stained cedar trim", "color": Color(0.34, 0.21, 0.14), "roughness": 0.66, "metallic": 0.0, "pattern": "wood_fine", "note": "Original procedural texture"},
	"oak-floor": {"label": "Smoked European oak floor", "color": Color(0.6, 0.42, 0.26), "roughness": 0.54, "metallic": 0.0, "pattern": "oak_planks", "note": "Original procedural texture · planks 180 mm"},
	"oak-furniture": {"label": "White oak joinery", "color": Color(0.67, 0.5, 0.32), "roughness": 0.58, "metallic": 0.0, "pattern": "wood_fine", "note": "Original procedural texture"},
	"walnut": {"label": "Oiled walnut", "color": Color(0.3, 0.2, 0.14), "roughness": 0.5, "metallic": 0.0, "pattern": "wood_fine", "note": "Original procedural texture"},
	"deck-wood": {"label": "Weathered deck boards", "color": Color(0.5, 0.4, 0.31), "roughness": 0.82, "metallic": 0.0, "pattern": "deck_boards", "note": "Original procedural texture · boards 145 mm"},
	"standing-seam": {"label": "Graphite standing-seam roof", "color": Color(0.105, 0.12, 0.125), "roughness": 0.38, "metallic": 0.72, "pattern": "metal_ribs", "note": "Original procedural texture · seams 420 mm"},
	"charcoal-metal": {"label": "Charcoal powder-coated aluminium", "color": Color(0.075, 0.08, 0.08), "roughness": 0.42, "metallic": 0.55, "pattern": "metal_satin", "note": "Original procedural texture"},
	"smoked-metal": {"label": "Smoked steel", "color": Color(0.15, 0.16, 0.16), "roughness": 0.34, "metallic": 0.78, "pattern": "metal_satin", "note": "Original procedural texture"},
	"brass": {"label": "Aged brass", "color": Color(0.62, 0.47, 0.24), "roughness": 0.32, "metallic": 0.86, "pattern": "metal_satin", "note": "Original procedural texture"},
	"concrete": {"label": "Board-formed concrete", "color": Color(0.56, 0.55, 0.52), "roughness": 0.86, "metallic": 0.0, "pattern": "concrete", "note": "Original procedural texture"},
	"plaster": {"label": "Warm lime plaster", "color": Color(0.86, 0.82, 0.74), "roughness": 0.9, "metallic": 0.0, "pattern": "plaster", "note": "Original procedural texture"},
	"olive-plaster": {"label": "Olive lime plaster", "color": Color(0.27, 0.33, 0.23), "roughness": 0.88, "metallic": 0.0, "pattern": "plaster", "note": "Original procedural texture"},
	"bath-tile": {"label": "Hand-glazed olive tile", "color": Color(0.38, 0.48, 0.32), "roughness": 0.3, "metallic": 0.0, "pattern": "zellige", "note": "Original procedural texture"},
	"linen": {"label": "Oatmeal linen upholstery", "color": Color(0.76, 0.71, 0.61), "roughness": 0.94, "metallic": 0.0, "pattern": "fabric_weave", "note": "Original procedural texture"},
	"linen-green": {"label": "Forest linen upholstery", "color": Color(0.3, 0.37, 0.28), "roughness": 0.94, "metallic": 0.0, "pattern": "fabric_weave", "note": "Original procedural texture"},
	"rug-jute": {"label": "Hand-woven jute rug", "color": Color(0.63, 0.54, 0.4), "roughness": 0.96, "metallic": 0.0, "pattern": "fabric_weave", "note": "Original procedural texture"},
	"glass": {"label": "Low-iron glazing", "color": Color(0.72, 0.86, 0.84), "roughness": 0.05, "metallic": 0.0, "pattern": "glass", "note": "Original procedural shading · glass"},
	"ceramic": {"label": "Bone-glazed ceramic", "color": Color(0.9, 0.87, 0.8), "roughness": 0.22, "metallic": 0.0, "pattern": "plain", "note": "Original procedural shading"},
	"terracotta": {"label": "Terracotta", "color": Color(0.62, 0.36, 0.25), "roughness": 0.84, "metallic": 0.0, "pattern": "plaster", "note": "Original procedural texture"},
	"roof-sheathing": {"label": "Roof sheathing", "color": Color(0.71, 0.57, 0.37), "roughness": 0.86, "metallic": 0.0, "pattern": "osb", "note": "Original procedural texture · illustrative"},
	"sheathing": {"label": "Wall sheathing", "color": Color(0.72, 0.6, 0.41), "roughness": 0.86, "metallic": 0.0, "pattern": "osb", "note": "Original procedural texture · illustrative"},
	"timber-frame": {"label": "CLS timber framing", "color": Color(0.82, 0.62, 0.36), "roughness": 0.72, "metallic": 0.0, "pattern": "wood_fine", "note": "Original procedural texture · illustrative, not engineered"},
	"subfloor": {"label": "Plywood subfloor", "color": Color(0.66, 0.52, 0.34), "roughness": 0.8, "metallic": 0.0, "pattern": "osb", "note": "Original procedural texture"},
	"copper": {"label": "Hot-water copper", "color": Color(0.74, 0.34, 0.2), "roughness": 0.3, "metallic": 0.55, "pattern": "metal_satin", "note": "Generic service overlay · illustrative"},
	"blue-service": {"label": "Cold-water blue", "color": Color(0.2, 0.48, 0.75), "roughness": 0.32, "metallic": 0.3, "pattern": "metal_satin", "note": "Generic service overlay · illustrative"},
	"yellow-service": {"label": "Electrical yellow", "color": Color(0.86, 0.66, 0.18), "roughness": 0.42, "metallic": 0.1, "pattern": "metal_satin", "note": "Generic service overlay · illustrative"},
	"gravel": {"label": "Forest gravel path", "color": Color(0.5, 0.48, 0.43), "roughness": 0.95, "metallic": 0.0, "pattern": "gravel", "note": "Original procedural texture"},
	"soil": {"label": "Forest floor", "color": Color(0.24, 0.21, 0.15), "roughness": 0.98, "metallic": 0.0, "pattern": "forest_floor", "note": "Original procedural texture"},
	"ground-forest": {"label": "Moss and pine needles", "color": Color(0.24, 0.29, 0.17), "roughness": 0.97, "metallic": 0.0, "pattern": "forest_floor", "note": "Original procedural texture"},
	"bark": {"label": "Pine bark", "color": Color(0.28, 0.21, 0.15), "roughness": 0.94, "metallic": 0.0, "pattern": "bark", "note": "Original procedural texture"},
	"pine": {"label": "Pine foliage", "color": Color(0.16, 0.27, 0.17), "roughness": 0.86, "metallic": 0.0, "pattern": "foliage", "note": "Original procedural foliage"},
	"fern": {"label": "Fern and undergrowth", "color": Color(0.32, 0.43, 0.2), "roughness": 0.88, "metallic": 0.0, "pattern": "foliage", "note": "Original procedural foliage"},
	"rock": {"label": "Granite boulder", "color": Color(0.42, 0.42, 0.39), "roughness": 0.9, "metallic": 0.0, "pattern": "rock", "note": "Original procedural texture"},
	"emissive-warm": {"label": "Warm lamp diffuser", "color": Color(1.0, 0.78, 0.5), "roughness": 0.4, "metallic": 0.0, "pattern": "emissive", "note": "Original procedural shading · warm fixture glow"},
	"counter-stone": {"label": "Honed limestone counter", "color": Color(0.8, 0.76, 0.67), "roughness": 0.43, "metallic": 0.0, "pattern": "stone", "note": "Original procedural texture"},
	"linen-white": {"label": "White linen bedding", "color": Color(0.88, 0.85, 0.79), "roughness": 0.95, "metallic": 0.0, "pattern": "fabric_weave", "note": "Original procedural texture"},
	"leaf": {"label": "Living foliage", "color": Color(0.24, 0.36, 0.21), "roughness": 0.7, "metallic": 0.0, "pattern": "foliage", "note": "Original procedural foliage"},
	# Site presets (environment.gd): ground covers, paving and vegetation shared by all lots.
	"ground-grass": {"label": "Graded lawn grass", "color": Color(0.33, 0.45, 0.23), "roughness": 0.96, "metallic": 0.0, "pattern": "foliage", "note": "Original procedural texture · lawn"},
	"ground-sand": {"label": "Arid sandy ground", "color": Color(0.72, 0.59, 0.43), "roughness": 0.97, "metallic": 0.0, "pattern": "gravel", "note": "Original procedural texture · desert ground"},
	"ground-dry": {"label": "Coastal meadow grass", "color": Color(0.52, 0.56, 0.33), "roughness": 0.96, "metallic": 0.0, "pattern": "foliage", "note": "Original procedural texture · meadow"},
	"ground-alpine": {"label": "Rocky alpine slope", "color": Color(0.42, 0.43, 0.37), "roughness": 0.95, "metallic": 0.0, "pattern": "rock", "note": "Original procedural texture · alpine ground"},
	"paving": {"label": "Cast concrete paving", "color": Color(0.64, 0.63, 0.59), "roughness": 0.88, "metallic": 0.0, "pattern": "concrete", "note": "Original procedural texture · paving"},
	"asphalt": {"label": "Asphalt and street", "color": Color(0.17, 0.17, 0.18), "roughness": 0.9, "metallic": 0.0, "pattern": "gravel", "note": "Original procedural texture · street"},
	"scrub": {"label": "Dry scrub foliage", "color": Color(0.47, 0.45, 0.29), "roughness": 0.9, "metallic": 0.0, "pattern": "foliage", "note": "Original procedural foliage"},
	"evergreen": {"label": "Alpine evergreen foliage", "color": Color(0.1, 0.23, 0.16), "roughness": 0.86, "metallic": 0.0, "pattern": "foliage", "note": "Original procedural foliage"},
	"boulder-warm": {"label": "Desert sandstone boulder", "color": Color(0.55, 0.43, 0.33), "roughness": 0.92, "metallic": 0.0, "pattern": "rock", "note": "Original procedural texture"},
	"missing": {"label": "Missing asset placeholder", "color": Color(0.62, 0.42, 0.28), "roughness": 0.8, "metallic": 0.0, "pattern": "missing", "note": "Fallback placeholder for a missing library item"},
}

static func has_material(id: String) -> bool:
	return MATERIALS.has(id)

static func material_def(id: String) -> Dictionary:
	if MATERIALS.has(id):
		return MATERIALS[id]
	return MATERIALS["missing"]

static func missing_materials(project: Dictionary) -> Array:
	var missing: Array = []
	for wall in project.get("walls", []):
		for key in ["exteriorMaterial", "interiorMaterial"]:
			var mid := str(wall.get(key, ""))
			if mid != "" and not has_material(mid) and not missing.has(mid):
				missing.append(mid)
		var accent: Dictionary = wall.get("accent", {})
		if not accent.is_empty():
			var amid := str(accent.get("material", ""))
			if amid != "" and not has_material(amid) and not missing.has(amid):
				missing.append(amid)
	for room in project.get("rooms", []):
		var rid := str(room.get("floorMaterial", ""))
		if rid != "" and not has_material(rid) and not missing.has(rid):
			missing.append(rid)
	for item in project.get("furniture", []):
		var fid := str(item.get("material", ""))
		if fid != "" and not has_material(fid) and not missing.has(fid):
			missing.append(fid)
	for deck in project.get("decks", []):
		var did := str(deck.get("material", ""))
		if did != "" and not has_material(did) and not missing.has(did):
			missing.append(did)
	for roof in project.get("roofs", []):
		for key in ["material", "fasciaMaterial", "soffitMaterial"]:
			var rfid := str(roof.get(key, ""))
			if rfid != "" and not has_material(rfid) and not missing.has(rfid):
				missing.append(rfid)
	return missing

static func missing_asset_files(project: Dictionary) -> Array:
	## Optional external asset references (for example an imported GLB) that cannot be found.
	var missing: Array = []
	for item in project.get("furniture", []):
		var path := str(item.get("asset", ""))
		if path != "" and not FileAccess.file_exists(path) and not missing.has(path):
			missing.append(path)
	return missing
