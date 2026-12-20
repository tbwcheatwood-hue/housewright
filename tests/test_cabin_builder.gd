extends RefCounted
## Builder tests: the demo cabin produces tagged meshes for every layer, the preview mode is
## lighter, missing assets become placeholders and are reported, and a missing roof is reported.

const Cabin = preload("res://src/core/cabin.gd")
const Schema = preload("res://src/core/schema.gd")
const Builder = preload("res://src/scene/cabin_builder.gd")

func _layer_counts(meshes: Array) -> Dictionary:
	var out: Dictionary = {}
	for m in meshes:
		if m is GeometryInstance3D and m.has_meta("hw_layer"):
			var l := str(m.get_meta("hw_layer"))
			out[l] = int(out.get(l, 0)) + 1
	return out

func run(report: Callable) -> void:
	var p: Dictionary = Cabin.build()
	var parent := Node3D.new()
	var t0 := Time.get_ticks_msec()
	var res: Dictionary = Builder.build_house(parent, p)
	var ms := Time.get_ticks_msec() - t0
	var meshes: Array = res.get("all_meshes", [])
	var counts: Dictionary = _layer_counts(meshes)
	report.call("builder creates a full mesh set for the demo", meshes.size() > 400, "meshes=%d" % meshes.size())
	var house_layers := ["foundation", "framing", "services", "envelope", "finishes", "furnishings"]
	report.call("all six house layers are represented", house_layers.all(func(l): return int(counts.get(l, 0)) > 0), str(counts))
	report.call("site is built by the separate woodland environment, not the house builder", int(counts.get("site", 0)) == 0)
	report.call("pickable parts are tagged for selection", res.get("pickables", []).size() > 100, str(res.get("pickables", []).size()))
	report.call("demo builds without missing parts", res.get("missing_parts", []).is_empty(), str(res.get("missing_parts", [])))
	var roof_count := 0
	var roof_flag_ok := true
	for m in meshes:
		if m.has_meta("hw_roof"):
			if bool(m.get_meta("hw_roof")):
				roof_count += 1
			var layer := str(m.get_meta("hw_layer", ""))
			if bool(m.get_meta("hw_roof")) and not ["envelope", "framing", "finishes"].has(layer):
				roof_flag_ok = false
	report.call("roof meshes are flagged for roof-off", roof_count > 0, str(roof_count))
	report.call("only roof, framing and ceiling-finish meshes carry the roof flag", roof_flag_ok)
	var every_mesh_tagged := true
	for m in meshes:
		if m is GeometryInstance3D and (not m.has_meta("hw_layer") or not m.has_meta("hw_kind") or not m.has_meta("hw_pickable")):
			every_mesh_tagged = false
	report.call("every mesh is tagged with layer, kind and pickable", every_mesh_tagged)
	var bounds: AABB = res.get("bounds", AABB())
	report.call("bounds cover the cabin footprint and roof", bounds.size.x >= 15.0 and bounds.size.z >= 12.0 and bounds.size.y >= 5.0, str(bounds))
	var root_node: Node = res.get("root", null)
	report.call("house root is attached under the given parent", root_node != null and root_node.get_parent() == parent and parent.get_child_count() == 1)
	report.call("a full build finishes in reasonable time", ms < 30000, "%d ms" % ms)
	parent.free()

	# --- Preview mode is a lighter rebuild of the same project.
	var parent2 := Node3D.new()
	var prev: Dictionary = Builder.build_house(parent2, p, {"preview": true})
	var pmeshes: Array = prev.get("all_meshes", [])
	var pcounts: Dictionary = _layer_counts(pmeshes)
	report.call("preview mode creates fewer meshes than a full build", pmeshes.size() > 20 and pmeshes.size() < meshes.size(), "preview=%d full=%d" % [pmeshes.size(), meshes.size()])
	report.call("preview still draws the envelope and finishes layers", int(pcounts.get("envelope", 0)) > 0 and int(pcounts.get("finishes", 0)) > 0, str(pcounts))
	report.call("preview skips heavy furniture and services during a drag", int(pcounts.get("furnishings", 0)) == 0 and int(pcounts.get("services", 0)) == 0, str(pcounts))
	report.call("preview of the demo has no missing parts", prev.get("missing_parts", []).is_empty(), str(prev.get("missing_parts", [])))
	parent2.free()

	# --- Missing external asset becomes a placeholder and is reported, project untouched.
	var p2: Dictionary = p.duplicate(true)
	p2["furniture"].append({
		"id": "missing-chair", "type": "side-table", "name": "Imported chair",
		"position": [1.0, 1.5], "rotation": 0.0, "width": 0.5, "depth": 0.5, "height": 0.5,
		"material": "oak-furniture", "elevation": 0.0, "asset": "res://assets/library/not-shipped.glb",
	})
	var parent3 := Node3D.new()
	var res3: Dictionary = Builder.build_house(parent3, p2)
	var miss: Array = res3.get("missing_parts", [])
	var msg := ""
	for m in miss:
		if str(m).contains("Missing asset for Imported chair"):
			msg = str(m)
	report.call("missing asset is reported with the item name and path", msg.contains("Imported chair") and msg.contains("not-shipped.glb"), str(miss))
	report.call("missing asset report says a placeholder is shown and the project is unchanged", msg.contains("placeholder") and msg.contains("not changed"), msg)
	var ph: Node = res3.get("root", null).get_node_or_null("Missing_missing-chair") if res3.get("root", null) != null else null
	report.call("missing asset gets a placeholder node", ph != null)
	var ph_tagged_ok := false
	if ph != null:
		for c in ph.get_children():
			if c is GeometryInstance3D and str(c.get_meta("hw_layer", "")) == "furnishings":
				ph_tagged_ok = true
	report.call("placeholder is tagged as furnishings so layers can hide it", ph_tagged_ok)
	parent3.free()

	# --- A project without a roof is reported, not silently completed.
	var p3: Dictionary = p.duplicate(true)
	p3["roofs"] = []
	var parent4 := Node3D.new()
	var res4: Dictionary = Builder.build_house(parent4, p3, {"preview": true})
	report.call("missing roof definition is reported", res4.get("missing_parts", []).any(func(m): return str(m).to_lower().contains("roof")))
	report.call("roofless build still returns a house root", res4.get("root", null) != null)
	parent4.free()
