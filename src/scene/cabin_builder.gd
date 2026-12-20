extends RefCounted
class_name HWCabinBuilder
## Compatibility facade for the house builder. The real work lives in structure_builder.gd
## (orchestrator, incremental rebuilds) and src/scene/builders/* (foundation, framing, roof,
## deck, mep). Existing callers keep using build_house(parent, project, opts); callers that want
## dirty-flag incremental rebuilds use begin_session(parent, project, opts) and then
## session.update(project, opts).
##
## Every GeometryInstance3D under the returned "root" is tagged with hw_layer / hw_roof /
## hw_kind / hw_id / hw_pickable so the scene view can clip, ghost, isolate, fade and pick it.
## Result keys: {root, pickables, all_meshes, bounds, missing_parts, members, stats, rebuilt}.

const StructureBuilder = preload("res://src/scene/structure_builder.gd")

const LYR_SITE := "site"
const LYR_FOUNDATION := "foundation"
const LYR_FRAMING := "framing"
const LYR_SERVICES := "services"
const LYR_ENVELOPE := "envelope"
const LYR_FINISHES := "finishes"
const LYR_FURNISHINGS := "furnishings"

static func build_house(parent: Node3D, project: Dictionary, opts: Dictionary = {}) -> Dictionary:
	## Full stateless rebuild: clears the parent, builds HouseRoot and returns the result.
	return StructureBuilder.full_build(parent, project, opts)

static func begin_session(parent: Node3D, project: Dictionary, opts: Dictionary = {}) -> RefCounted:
	## Starts an incremental session (see HWStructureBuilder.begin).
	return StructureBuilder.begin(parent, project, opts)

static func subsystem_fingerprint(project: Dictionary, key: String, opts: Dictionary = {}) -> String:
	return StructureBuilder.subsystem_fingerprint(project, key, opts)
