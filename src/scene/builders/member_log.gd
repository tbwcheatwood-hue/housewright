extends RefCounted
class_name HWMemberLog
## Deterministic member metadata emitted by the structure builders (Phase 1C). The Phase 2
## takeoff engine aggregates these entries into lumber and concrete quantities and costs.
##
## Lumber entries:
##   {id, member, category, material="lumber", nominal, thickness_in, width_in, width_mm,
##    depth_mm, length_m, board_feet, levelId, system, layer, roof}
## Concrete entries:
##   {id, member, category="foundation", material="concrete", nominal="", thickness_in, width_in,
##    width_mm, depth_mm, length_m, board_feet, volume_m3, levelId, system="foundation",
##    layer="foundation", roof=false}
##
## `nominal` is the North American nominal size; width_mm/depth_mm are the dressed (actual)
## dimensions. board_feet = thickness_in * width_in * (length_m / 0.3048) / 12 (nominal inches).

const LUMBER := {
	"2x4": {"thickness_in": 2.0, "width_in": 4.0, "width_mm": 38.0, "depth_mm": 89.0},
	"2x6": {"thickness_in": 2.0, "width_in": 6.0, "width_mm": 38.0, "depth_mm": 140.0},
	"2x8": {"thickness_in": 2.0, "width_in": 8.0, "width_mm": 38.0, "depth_mm": 184.0},
	"2x10": {"thickness_in": 2.0, "width_in": 10.0, "width_mm": 38.0, "depth_mm": 235.0},
	"2x12": {"thickness_in": 2.0, "width_in": 12.0, "width_mm": 38.0, "depth_mm": 286.0},
	"1x6": {"thickness_in": 1.0, "width_in": 6.0, "width_mm": 19.0, "depth_mm": 140.0},
	"4x4": {"thickness_in": 4.0, "width_in": 4.0, "width_mm": 89.0, "depth_mm": 89.0},
	"6x6": {"thickness_in": 6.0, "width_in": 6.0, "width_mm": 140.0, "depth_mm": 140.0},
}

static func lumber(id: String, member: String, nominal: String, length_m: float, level_id: String, system: String, layer: String, roof: bool) -> Dictionary:
	var key: String = nominal if LUMBER.has(nominal) else "2x4"
	var spec: Dictionary = LUMBER[key]
	var t_in: float = float(spec["thickness_in"])
	var w_in: float = float(spec["width_in"])
	var len_m: float = snappedf(maxf(length_m, 0.0), 0.0001)
	var len_ft: float = len_m / 0.3048
	return {
		"id": id,
		"member": member,
		"category": system,
		"material": "lumber",
		"nominal": key,
		"thickness_in": t_in,
		"width_in": w_in,
		"width_mm": float(spec["width_mm"]),
		"depth_mm": float(spec["depth_mm"]),
		"length_m": len_m,
		"board_feet": snappedf(t_in * w_in * len_ft / 12.0, 0.0001),
		"levelId": level_id,
		"system": system,
		"layer": layer,
		"roof": roof,
	}

static func concrete(id: String, member: String, volume_m3: float, level_id: String) -> Dictionary:
	return {
		"id": id,
		"member": member,
		"category": "foundation",
		"material": "concrete",
		"nominal": "",
		"thickness_in": 0.0,
		"width_in": 0.0,
		"width_mm": 0.0,
		"depth_mm": 0.0,
		"length_m": 0.0,
		"board_feet": 0.0,
		"volume_m3": snappedf(maxf(volume_m3, 0.0), 0.0001),
		"levelId": level_id,
		"system": "foundation",
		"layer": "foundation",
		"roof": false,
	}
