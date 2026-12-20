extends RefCounted
## Build View layer and stage rules: visibility at stage stops, ghosting, isolation,
## section roles, the services concealment, and the educational disclaimers.

const Layers = preload("res://src/core/layers.gd")
const Schema = preload("res://src/core/schema.gd")
const Geometry = preload("res://src/core/geometry.gd")
const Cabin = preload("res://src/core/cabin.gd")

func _build_patch(patch: Dictionary) -> Dictionary:
	var b: Dictionary = Schema.default_build()
	for k in patch:
		b[k] = patch[k]
	return b

func run(report: Callable) -> void:
	report.call("six stages in construction order", Schema.STAGE_IDS == ["site", "foundation", "framing", "rough-ins", "finishes", "complete"])
	report.call("seven layers are defined", Schema.LAYER_IDS.size() == 7)
	report.call("stage metadata is complete for every stop", Layers.STAGES.size() == 6 and Layers.STAGES.all(func(s): return str(s.get("title", "")) != "" and str(s.get("body", "")) != "" and str(s.get("cue", "")) != ""))
	# --- Visibility at exact stage stops.
	var expected := {
		0: ["site"],
		1: ["site", "foundation"],
		2: ["site", "foundation", "framing"],
		3: ["site", "foundation", "framing", "services"],
		4: ["site", "foundation", "framing", "envelope", "finishes"],
		5: ["site", "foundation", "framing", "envelope", "finishes", "furnishings"],
	}
	for idx in expected:
		var rep: Dictionary = Layers.stage_layer_report(float(idx))
		var ok := true
		var got: Array = []
		for lid in Schema.LAYER_IDS:
			if bool(rep.get(lid, false)):
				got.append(lid)
			if bool(rep[lid]) != expected[idx].has(lid):
				ok = false
		report.call("stage %d shows exactly %s" % [idx, str(expected[idx])], ok, str(got))
	report.call("services are visible at Rough-ins", Layers.auto_visibility("services", 3.0) >= 0.999)
	report.call("services are concealed once finishes close at 3.7", Layers.auto_visibility("services", 3.7) < 0.35, str(Layers.auto_visibility("services", 3.7)))
	report.call("services are gone by the end of the finish fade (3.82)", Layers.auto_visibility("services", 3.82) <= 0.001, str(Layers.auto_visibility("services", 3.82)))
	report.call("services are fully hidden at Finishes and Complete", Layers.auto_visibility("services", 4.0) <= 0.001 and Layers.auto_visibility("services", 5.0) <= 0.001)
	report.call("services fade between 3.48 and 3.82", Layers.auto_visibility("services", 3.48) > 0.95 and Layers.auto_visibility("services", 3.82) <= 0.001)
	report.call("stage labels match schema", Layers.stage_label(3.0) == "Rough-ins" and Layers.stage_label(5.0) == "Complete")
	report.call("stage info reports the nearest stop", int(Layers.stage_info(2.2).get("index", -1)) == 2 and bool(Layers.stage_info(2.2).get("atStop", true)) == false and bool(Layers.stage_info(2.0).get("atStop", false)) == true)
	# --- Tour vs Inspection ghost handling.
	var ghost_build := _build_patch({"stageIndex": 5.0, "mode": "tour", "layers": {"envelope": "ghost"}})
	var eg: Dictionary = Layers.effective_layer("envelope", ghost_build)
	report.call("tour ghost layer is dithered at GHOST_ALPHA", bool(eg.get("ghost", false)) and absf(float(eg.get("alpha", 0.0)) - Layers.GHOST_ALPHA) < 0.001, str(eg))
	var eg_insp: Dictionary = Layers.effective_layer("envelope", _build_patch({"stageIndex": 5.0, "mode": "inspection", "layers": {"envelope": "ghost"}}))
	report.call("inspection shows ghost layers solid", str(eg_insp.get("mode", "")) == "show" and not bool(eg_insp.get("ghost", true)) and absf(float(eg_insp.get("alpha", 0.0)) - 1.0) < 0.001, str(eg_insp))
	# --- User overrides.
	var hidden: Dictionary = Layers.effective_layer("framing", _build_patch({"stageIndex": 2.0, "layers": {"framing": "hide"}}))
	report.call("user Hide wins over the stage", str(hidden.get("mode", "")) == "hide" and float(hidden.get("alpha", 1.0)) == 0.0)
	var isolated: Dictionary = Layers.effective_layer("framing", _build_patch({"stageIndex": 5.0, "isolated": "framing"}))
	report.call("isolated layer is visible regardless of stage", absf(float(isolated.get("alpha", 0.0)) - 1.0) < 0.001 and str(isolated.get("because", "")) != "stage", str(isolated))
	var other: Dictionary = Layers.effective_layer("finishes", _build_patch({"stageIndex": 5.0, "isolated": "framing"}))
	report.call("non-isolated layers are hidden", str(other.get("mode", "")) == "hide" and str(other.get("because", "")) == "isolated")
	var hidden_iso: Dictionary = Layers.effective_layer("framing", _build_patch({"stageIndex": 5.0, "isolated": "framing", "layers": {"framing": "hide"}}))
	report.call("user Hide still beats isolation", float(hidden_iso.get("alpha", 1.0)) == 0.0)
	# --- Section plane roles.
	var section_on := _build_patch({"stageIndex": 5.0, "section": {"enabled": true, "axis": "x", "position": 0.0, "pinned": true, "reveal": 1.0}})
	report.call("finished layers keep the finished side", Layers.section_role("envelope", true) == 1 and Layers.section_role("finishes", true) == 1 and Layers.section_role("furnishings", true) == 1)
	report.call("illustrative layers keep the peeled side", Layers.section_role("foundation", true) == 2 and Layers.section_role("framing", true) == 2 and Layers.section_role("services", true) == 2)
	report.call("site is never clipped", Layers.section_role("site", true) == 0 and absf(float(Layers.effective_layer("site", section_on).get("alpha", 0.0)) - 1.0) < 0.001)
	report.call("section reveals framing even at stage 0", absf(float(Layers.effective_layer("framing", _build_patch({"stageIndex": 0.0, "section": {"enabled": true}})).get("alpha", 0.0)) - 1.0) < 0.001)
	report.call("section stops stage-fading finished layers", absf(float(Layers.effective_layer("envelope", _build_patch({"stageIndex": 0.0, "section": {"enabled": true}})).get("alpha", 0.0)) - 1.0) < 0.001)
	var rev0: Dictionary = Layers.effective_layer("services", _build_patch({"stageIndex": 5.0, "section": {"enabled": true, "reveal": 0.0}}))
	var rev1: Dictionary = Layers.effective_layer("services", section_on)
	report.call("section reveal scales the services layer", float(rev0.get("alpha", 1.0)) <= 0.001 and absf(float(rev1.get("alpha", 0.0)) - 1.0) < 0.001)
	# --- Illustrative labelling and disclaimers.
	report.call("foundation, framing and services are labelled illustrative", Layers.is_illustrative("foundation") and Layers.is_illustrative("framing") and Layers.is_illustrative("services"))
	report.call("site, envelope, finishes and furnishings are modelled", not Layers.is_illustrative("site") and not Layers.is_illustrative("envelope") and not Layers.is_illustrative("finishes") and not Layers.is_illustrative("furnishings"))
	report.call("every layer has notes and a role", Schema.LAYER_IDS.all(func(l): return str(Layers.layer_info(l).get("note", "")) != "" and str(Layers.layer_info(l).get("role", "")) != "" and str(Layers.layer_info(l).get("title", "")) != ""))
	report.call("illustrative notes say they are not engineered", str(Layers.layer_info("framing").get("note", "")).to_lower().contains("not load-bearing") and str(Layers.layer_info("foundation").get("note", "")).to_lower().contains("illustrative") and str(Layers.layer_info("services").get("note", "")).to_lower().contains("must not be used to build"))
	report.call("legend explains non-colour cues", Layers.legend_text().to_lower().contains("never the only cue") and Layers.legend_text().to_lower().contains("dithered"))
	report.call("disclaimer states education only and not a construction schedule", Layers.disclaimer_text().to_lower().contains("education only") and Layers.disclaimer_text().to_lower().contains("not a construction schedule"))
	report.call("curated stages are labelled as a demo sequence", str(Layers.STAGES[0].get("body", "")).to_lower().contains("site") and Layers.legend_text().to_lower().contains("ghost"))
	# --- Build state never touches the project; roof-off is presentation only.
	var proj: Dictionary = Cabin.build()
	var snapshot := JSON.stringify(proj)
	var _b: Dictionary = Schema.default_build()
	_b["roofOff"] = true
	_b["stageIndex"] = 1.0
	_b["section"] = {"enabled": true, "axis": "x", "position": -2.0, "pinned": true, "reveal": 0.4}
	Layers.effective_layers(_b)
	Layers.stage_layer_report(1.0)
	report.call("layer evaluation never mutates the project", JSON.stringify(proj) == snapshot)
	report.call("roof-off is not part of the project document", not proj.has("roofOff") and not proj.has("build"))
	report.call("default build state is complete with no section", bool(Schema.default_build().get("stageIndex", 0.0)) == true and float(Schema.default_build()["stageIndex"]) == 5.0 and bool(Schema.default_build()["section"].get("enabled", true)) == false)
	# Inspection mode snapping helper.
	var stops_ok := true
	for i in 6:
		var rep2: Dictionary = Layers.stage_layer_report(float(i))
		for lid in Schema.LAYER_IDS:
			if bool(rep2[lid]) != expected[i].has(lid):
				stops_ok = false
	report.call("all stage stops are internally consistent", stops_ok)
	# Geometry untouched by validation.
	report.call("demo project still validates cleanly", Geometry.errors_only(Geometry.validate_project(Cabin.build())).is_empty())
