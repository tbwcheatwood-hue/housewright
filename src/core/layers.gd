extends RefCounted
class_name HWLayers
## Build View rules: stage playback visibility, per-layer mode, section roles and notes.
## Pure functions over project-independent state. This file never edits the project.
##
## AGENT 2 owns this file. Keep these public functions stable: SceneView and Build UI use them.
##
## Modeled layers (site, envelope, finishes, furnishings) come directly from the editable
## project. Illustrative layers (foundation, framing, services) are educational overlays
## only: they are never engineered sizes, load-bearing specifications or trade instructions.
## The roof-off switch is presentation state: SceneView hides meshes flagged hw_roof; it is
## not applied here and never touches the plan.

const Schema = preload("res://src/core/schema.gd")

const GHOST_ALPHA := 0.24
## These layers are teaching overlays, not construction documents.
const ILLUSTRATIVE_LAYERS := ["foundation", "framing", "services"]
const FINISHED_SIDE_LAYERS := ["envelope", "finishes", "furnishings"]
const PEELED_SIDE_LAYERS := ["foundation", "framing", "services"]

## Curated demo sequence, not a construction schedule.
const STAGES := [
	{
		"id": "site", "label": "Site", "short": "01", "title": "Site",
		"body": "Bare ground, the clearing, the gravel path and the trees that stay. The site layer lives outside the house model, so editing a wall never touches the forest.",
		"cue": "Clearing · path · retained trees",
	},
	{
		"id": "foundation", "label": "Foundation", "short": "02", "title": "Foundation",
		"body": "Concrete slab, footings, piers and deck posts. These are simple illustrative solids, not engineered sizes or setting-out drawings.",
		"cue": "Slab · piers · deck posts",
	},
	{
		"id": "framing", "label": "Framing", "short": "03", "title": "Framing",
		"body": "Floor frame, wall studs, plates, headers and rafters. The frame gives the house its shape and shows where openings are carried. It is illustrative light-timber framing, not a structural design.",
		"cue": "Floor frame · wall framing · roof framing",
	},
	{
		"id": "rough-ins", "label": "Rough-ins", "short": "04", "title": "Rough-ins",
		"body": "Generic cold-water, hot-water and electrical routes run through the open frame. They show that services pass inside walls and ceilings. They are not plumbing or wiring instructions.",
		"cue": "Cold water · hot water · electrical",
	},
	{
		"id": "finishes", "label": "Finishes", "short": "05", "title": "Finishes",
		"body": "Cedar siding, roof sheathing and standing-seam metal close the envelope. Inside, oak floors, lime plaster, tile and fixed joinery make the rooms usable.",
		"cue": "Envelope · floors · linings · joinery",
	},
	{
		"id": "complete", "label": "Complete", "short": "06", "title": "Complete",
		"body": "Furniture, rugs, plants and warm fixtures complete the cabin. Everything in this stage comes from the same editable project shown in Plan and Walkthrough.",
		"cue": "Furniture · rugs · light fittings",
	},
]

## Stage index at which each layer starts and finishes appearing in Tour mode.
## Values are in stage-index units (0 = Site, 5 = Complete). At exact stage stops every
## expected layer is fully visible; Inspection mode snaps to those stops.
const REVEAL_RANGES := {
	"site": [-1.0, -0.5],
	"foundation": [0.62, 0.96],
	"framing": [1.62, 1.96],
	"services": [2.66, 2.97],
	"envelope": [3.52, 3.86],
	"finishes": [3.68, 3.98],
	"furnishings": [4.86, 5.0],
}

const LAYER_INFO := {
	"site": {
		"title": "Site",
		"kind": "Modeled",
		"role": "Ground, gravel path, rocks, ferns and trees. Retained trees and undergrowth are instanced from the site settings, not from the floor plan.",
		"note": "The clearing keeps the house and deck footprint free. Trees sway in a quiet wind in Showcase and Capture; the motion is disabled in Edit and reduced-motion mode.",
	},
	"foundation": {
		"title": "Foundation",
		"kind": "Illustrative",
		"role": "A simple concrete slab, perimeter footings, piers under the deck and posts at the deck corners.",
		"note": "Sizes and positions are illustrative only. The app does not size footings, reinforce concrete or check ground conditions.",
	},
	"framing": {
		"title": "Framing",
		"kind": "Illustrative",
		"role": "Sill and top plates, studs at regular centres, headers over openings, floor joists, ridge board and rafters on the gable roof.",
		"note": "Stud spacing and member sizes are illustrative light-timber rules of thumb. They are not load-bearing specifications. Openings follow the same offsets as the plan, so a moved wall carries its studs and openings with it.",
	},
	"services": {
		"title": "Services",
		"kind": "Illustrative",
		"role": "Colour-coded generic routes: blue for cold water, copper for hot water and yellow for electrical runs.",
		"note": "Routes are schematic. They do not describe real plumbing, wiring, fixtures or code requirements, and must not be used to build.",
	},
	"envelope": {
		"title": "Envelope",
		"kind": "Modeled",
		"role": "Cedar board siding, wall sheathing, roof sheathing, standing-seam metal roof, flashing, fascia, window frames, glazing, doors and the gable screen.",
		"note": "Built directly from the editable walls and openings. Change an opening on the plan and the frame, glass and surrounding siding update with it.",
	},
	"finishes": {
		"title": "Finishes",
		"kind": "Modeled",
		"role": "Oak floor planks and tile, lime plaster linings, the olive accent wall, warm timber ceilings, skirting, door leaves, kitchen joinery and deck boards.",
		"note": "Also derived from the project. Floor cells come from the same room calculation used by the plan, so areas and geometry always agree.",
	},
	"furnishings": {
		"title": "Furnishings",
		"kind": "Modeled",
		"role": "Loose furniture, rugs, plants, lights and small objects from the furniture library.",
		"note": "Each piece is a project object with a stable ID. Move or delete it in Plan and the same piece moves or disappears here.",
	},
}

static func stage_index_for(id: String) -> int:
	return Schema.STAGE_IDS.find(id)

static func stage_for_index(stage_index: float) -> int:
	return clampi(int(round(stage_index)), 0, Schema.STAGE_IDS.size() - 1)

static func stage_id_at(stage_index: float) -> String:
	return Schema.STAGE_IDS[stage_for_index(stage_index)]

static func stage_info(stage_index: float) -> Dictionary:
	## Nearest stage metadata plus the continuous scrub position.
	var idx := stage_for_index(stage_index)
	var info: Dictionary = STAGES[idx].duplicate(true)
	info["index"] = idx
	info["continuousIndex"] = clampf(stage_index, 0.0, 5.0)
	info["atStop"] = absf(stage_index - float(idx)) < 0.01
	return info

static func stage_label(stage_index: float) -> String:
	return Schema.STAGE_LABELS[stage_for_index(stage_index)]

static func layer_info(layer: String) -> Dictionary:
	return LAYER_INFO.get(layer, {})

static func layer_color(layer: String) -> Color:
	return Schema.LAYER_COLORS.get(layer, Schema.C_MOSS)

static func auto_visibility(layer: String, stage_index: float) -> float:
	if not REVEAL_RANGES.has(layer):
		return 0.0
	var r: Array = REVEAL_RANGES[layer]
	var a: float = float(r[0])
	var b: float = float(r[1])
	if b <= a:
		return 1.0 if stage_index >= b else 0.0
	var v: float = smoothstep(a, b, stage_index)
	# Services are exposed only while the frame is open. Once linings and finishes close the
	# envelope, the illustrative pipe and cable runs are concealed as they would be on site.
	if layer == "services":
		v *= 1.0 - smoothstep(3.48, 3.82, stage_index)
	return v

static func is_illustrative(layer: String) -> bool:
	return ILLUSTRATIVE_LAYERS.has(layer)

static func layer_kind(layer: String) -> String:
	## "Illustrative" or "Modeled", used by panels and inspection labels.
	return "Illustrative" if is_illustrative(layer) else "Modeled"

static func section_role(layer: String, section_active: bool) -> int:
	## Which side of the section plane keeps this layer. 0 = never clipped (site);
	## 1 = kept on the finished side (envelope, finishes, furnishings);
	## 2 = kept on the peeled side (foundation, framing, services).
	if not section_active:
		return 0
	if FINISHED_SIDE_LAYERS.has(layer):
		return 1
	if PEELED_SIDE_LAYERS.has(layer):
		return 2
	return 0

static func effective_layer(layer: String, build: Dictionary, stage_index: float = -1.0) -> Dictionary:
	## Final visibility for one layer. Never mutates build.
	## Returns {layer, mode, alpha, auto, role, ghost, because}.
	## Precedence: user Hide > user Ghost (shown exactly in Inspection) > Isolate >
	## section side (finished vs peeled, services scaled by section.reveal) > stage fade.
	## A layer that is still fading in keeps alpha between 0 and 1 in Tour mode so the
	## renderer can dissolve it. Inspection callers pass snapped stage indices.
	var idx: float = float(build.get("stageIndex", 5.0)) if stage_index < 0.0 else stage_index
	idx = clampf(idx, 0.0, 5.0)
	var layers: Dictionary = build.get("layers", {})
	var user_mode := str(layers.get(layer, "show"))
	var isolated := str(build.get("isolated", ""))
	var section_active: bool = bool(build.get("section", {}).get("enabled", false))
	var role := section_role(layer, section_active)
	var auto: float
	var because := "stage"

	if isolated != "":
		if layer != isolated:
			return {"layer": layer, "mode": "hide", "alpha": 0.0, "auto": 0.0, "role": role, "ghost": false, "because": "isolated"}
		auto = 1.0
		because = "isolated"
	elif section_active and role != 0:
		auto = 1.0
		because = "section"
		if layer == "services":
			auto = clampf(float(build.get("section", {}).get("reveal", 1.0)), 0.0, 1.0)
	else:
		auto = auto_visibility(layer, idx)
	# Supporting walls and foundation read as one assembly when a section opens the house.
	# (They are already 1.0 in section mode; this keeps intent explicit.)
	if section_active and isolated == "" and (layer == "framing" or layer == "foundation"):
		if user_mode != "hide":
			auto = 1.0
			because = "section"

	var mode := user_mode
	if str(build.get("mode", "tour")) == "inspection" and mode == "ghost":
		mode = "show"
	if mode == "hide":
		return {"layer": layer, "mode": "hide", "alpha": 0.0, "auto": auto, "role": role, "ghost": false, "because": "user"}
	if auto <= 0.001:
		return {"layer": layer, "mode": "hide", "alpha": 0.0, "auto": 0.0, "role": role, "ghost": false, "because": because}
	var ghost := mode == "ghost"
	var alpha: float = auto * (GHOST_ALPHA if ghost else 1.0)
	return {"layer": layer, "mode": mode, "alpha": alpha, "auto": auto, "role": role, "ghost": ghost, "because": because}

static func effective_layers(build: Dictionary, stage_index: float = -1.0) -> Dictionary:
	var out: Dictionary = {}
	for layer in Schema.LAYER_IDS:
		out[layer] = effective_layer(layer, build, stage_index)
	return out

static func stage_layer_report(stage_index: float) -> Dictionary:
	## For direct inspection mode: which layers are fully visible at an exact stage stop.
	var out: Dictionary = {}
	for layer in Schema.LAYER_IDS:
		out[layer] = auto_visibility(layer, float(stage_for_index(stage_index))) >= 0.999
	return out

static func describe_layer(layer: String) -> String:
	var info: Dictionary = layer_info(layer)
	if info.is_empty():
		return ""
	return "%s · %s" % [str(info.get("kind", "Modeled")), str(info.get("note", ""))]

static func legend_text() -> String:
	return "Each layer has a name, a colour and a note. Colour is never the only cue: clipped edges get a bright cut face, ghost layers are desaturated and dithered, and missing assemblies stay visibly missing."

static func disclaimer_text() -> String:
	return "Curated demo sequence. Illustrative layers are for design exploration and education only — not a construction schedule, structural design or building instructions."

# ---------------------------------------------------------------------------
# MEP sub-layers (Phase 3C): the services layer splits into Electrical, Plumbing and HVAC.
# State lives in the build dictionary as build["mep"] = {system: "show" | "hide"}; missing
# entries default to "show". Services meshes carry meta "hw_system" (set by mep_builder.gd);
# meshes without that meta follow the aggregate services layer only. None of these helpers
# mutate their arguments or touch the project document.
# ---------------------------------------------------------------------------

const MEP_LAYERS := ["electrical", "plumbing", "hvac"]
const MEP_LABELS := {"electrical": "Electrical", "plumbing": "Plumbing", "hvac": "HVAC"}
const MEP_INFO := {
	"electrical": "Panel, outlets, switches, fixtures and wire runs. Circuits are labelled 15A or 20A; loads are estimates.",
	"plumbing": "Hot and cold supply lines, drains, vents and stacks. Slopes are shown as percentages.",
	"hvac": "Supply and return duct runs with registers and equipment. Routes follow the plan points you draw.",
}

static func default_mep_state() -> Dictionary:
	return {"electrical": "show", "plumbing": "show", "hvac": "show"}

static func mep_state(build: Dictionary) -> Dictionary:
	## Per-system mode ("show" or "hide") with missing entries defaulting to "show".
	var out: Dictionary = default_mep_state()
	var raw = build.get("mep", {})
	if raw is Dictionary:
		for system in MEP_LAYERS:
			var mode := str((raw as Dictionary).get(system, "show"))
			out[system] = "show" if mode == "show" else "hide"
	return out

static func mep_visible(build: Dictionary, system: String) -> bool:
	## True when the MEP sub-layer is shown (and for unknown systems, so they never vanish).
	if not MEP_LAYERS.has(system):
		return true
	return str(mep_state(build).get(system, "show")) == "show"

static func mep_patch(system: String, visible: bool) -> Dictionary:
	## Patch for AppState.set_build(): {"mep": {system: "show"|"hide"}}. Empty for unknown systems.
	if not MEP_LAYERS.has(system):
		return {}
	return {"mep": {system: "show" if visible else "hide"}}

static func set_mep_visible(build: Dictionary, system: String, visible: bool) -> Dictionary:
	## Returns a copy of build with one MEP sub-layer set. Never mutates build.
	var out: Dictionary = build.duplicate(true)
	if not out.has("mep") or not (out["mep"] is Dictionary):
		out["mep"] = default_mep_state()
	if MEP_LAYERS.has(system):
		out["mep"][system] = "show" if visible else "hide"
	return out

static func mep_label(system: String) -> String:
	return str(MEP_LABELS.get(system, system.capitalize()))

static func mep_info(system: String) -> String:
	return str(MEP_INFO.get(system, ""))
