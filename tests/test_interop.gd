extends RefCounted
## Interop tests: glTF export/import and custom furniture, DXF, SVG/HTML sheet, underlay import
## and calibration, and the vision-trace parser.

const Cabin = preload("res://src/core/cabin.gd")
const GLTF = preload("res://src/core/gltf_interop.gd")
const Dxf = preload("res://src/core/dxf_export.gd")
const Sheet = preload("res://src/core/sheet_export.gd")
const Underlay = preload("res://src/plan/plan_underlay.gd")
const Vision = preload("res://src/core/vision_trace.gd")

func _close(a: float, b: float, tol: float = 0.001) -> bool:
	return absf(a - b) <= tol

func _app() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null("AppState")

func _remove_file(path: String) -> void:
	var abs_path: String = path
	if path.begins_with("user://") or path.begins_with("res://"):
		abs_path = ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(abs_path):
		DirAccess.remove_absolute(abs_path)

func _remove_tree(abs_dir: String) -> void:
	var d := DirAccess.open(abs_dir)
	if d != null:
		for f in d.get_files():
			d.remove(f)
	DirAccess.remove_absolute(abs_dir)

func _make_glb(path: String) -> Dictionary:
	var root := Node3D.new()
	root.name = "TestBox"
	var mi := MeshInstance3D.new()
	mi.name = "Box"
	var box := BoxMesh.new()
	box.size = Vector3(0.5, 0.95, 0.5)
	mi.mesh = box
	root.add_child(mi)
	mi.owner = root
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err: int = doc.append_from_scene(root, state)
	if err == OK:
		err = doc.write_to_filesystem(state, path)
	root.free()
	return {"ok": err == OK, "error": err}

func _svg_elements(svg: String) -> Dictionary:
	var parser := XMLParser.new()
	var opened: int = parser.open_buffer(svg.to_utf8_buffer())
	if opened != OK:
		return {"ok": false, "elements": 0}
	var elements := 0
	var err := parser.read()
	var guard := 0
	while err == OK and guard < 100000:
		if parser.get_node_type() == XMLParser.NODE_ELEMENT:
			elements += 1
		err = parser.read()
		guard += 1
	return {"ok": elements > 50, "elements": elements}

func run(report: Callable) -> void:
	var p: Dictionary = Cabin.build()
	var snapshot: String = JSON.stringify(p)
	var stamp := str(Time.get_ticks_usec())
	var tmp_dir := "user://exports/_selftest_%s" % stamp
	var abs_dir := ProjectSettings.globalize_path(tmp_dir)
	DirAccess.make_dir_recursive_absolute(abs_dir)

	# --- glTF export / import.
	var glb_path := abs_dir + "/house.glb"
	var ex: Dictionary = GLTF.export_glb(p, glb_path)
	report.call("export_glb writes a valid binary glTF of the demo house", bool(ex.get("ok", false)) and FileAccess.file_exists(glb_path) and int(ex.get("size", 0)) > 10000 and int(ex.get("meshes", 0)) > 100 and int(ex.get("nodes", 0)) > 100, str(ex))
	var head_bytes := FileAccess.get_file_as_bytes(glb_path)
	var magic := ""
	if head_bytes.size() >= 4:
		magic = head_bytes.slice(0, 4).get_string_from_ascii()
	report.call("exported file starts with the glTF binary magic", magic == "glTF", magic)
	var im: Dictionary = GLTF.import_glb(glb_path)
	var ib: AABB = im.get("bounds", AABB())
	report.call("exported glb imports back with the cabin bounds", bool(im.get("ok", false)) and ib.size.x > 13.0 and ib.size.y > 5.0 and ib.size.z > 8.0 and int(im.get("mesh_count", 0)) > 100, "bounds=%s meshes=%d" % [str(ib), int(im.get("mesh_count", 0))])
	var imported_root: Variant = im.get("root", null)
	if imported_root is Node:
		(imported_root as Node).free()
	report.call("import_glb on a missing file fails with a clear error", bool(GLTF.import_glb(abs_dir + "/nope.glb").get("ok", true)) == false and str(GLTF.import_glb(abs_dir + "/nope.glb").get("error", "")).contains("not found"))
	var glb_cut := abs_dir + "/frame.glb"
	var ex_cut: Dictionary = GLTF.export_glb(p, glb_cut, {"layer_modes": {"framing": "hide", "furnishings": "hide"}, "roof_off": true})
	report.call("export_glb can omit cutaway layers and the roof", bool(ex_cut.get("ok", false)) and int(ex_cut.get("size", 0)) < int(ex.get("size", 0)) and int(ex_cut.get("meshes", 0)) < int(ex.get("meshes", 0)), "%d vs %d bytes" % [int(ex_cut.get("size", 0)), int(ex.get("size", 0))])
	report.call("export_glb refuses an empty path", bool(GLTF.export_glb(p, "  ").get("ok", true)) == false)

	# --- glTF furniture import + placement through AppState.
	var app: Node = _app()
	report.call("AppState autoload is available for placement tests", app != null)
	var chair_src := abs_dir + "/chair.glb"
	var made: Dictionary = _make_glb(chair_src)
	report.call("test chair glb was generated for the import test", bool(made.get("ok", false)) and FileAccess.file_exists(chair_src), str(made))
	if app != null and FileAccess.file_exists(chair_src):
		var before: int = (app.get("project").get("furniture", []) as Array).size()
		var imp: Dictionary = GLTF.import_furniture(chair_src, "Test Chair")
		var asset_uri := str(imp.get("asset", ""))
		report.call("import_furniture copies the model into user://assets and measures it", bool(imp.get("ok", false)) and asset_uri.begins_with("user://assets/") and FileAccess.file_exists(ProjectSettings.globalize_path(asset_uri)) and _close(float(imp.get("width", 0.0)), 0.5, 0.01) and _close(float(imp.get("height", 0.0)), 0.95, 0.01), "%s %s x %s x %s" % [asset_uri, str(imp.get("width", 0)), str(imp.get("depth", 0)), str(imp.get("height", 0))])
		var bad_imp: Dictionary = GLTF.import_furniture(abs_dir + "/missing.glb", "Missing")
		report.call("import_furniture rejects a missing file", bool(bad_imp.get("ok", true)) == false)
		var placed: Dictionary = GLTF.place_imported_furniture(chair_src, "Test Chair", [2.0, 2.0])
		var proj_after: Dictionary = app.get("project")
		var furn: Array = proj_after.get("furniture", [])
		var last: Dictionary = furn[furn.size() - 1] if furn.size() > before else {}
		report.call("place_imported_furniture adds a custom furniture entity on the shared undo stack", bool(placed.get("ok", false)) and furn.size() == before + 1 and str(last.get("type", "")) == "custom" and str(last.get("asset", "")) == asset_uri and str(last.get("entityType", "")) == "Furniture" and str(last.get("name", "")) == "Test Chair", str(placed))
		var undone: bool = bool(app.call("undo"))
		report.call("undo removes the imported furniture", undone and ((app.get("project") as Dictionary).get("furniture", []) as Array).size() == before, str((app.get("project") as Dictionary).get("furniture", []).size()))
		_remove_file(asset_uri)
		report.call("imported asset copy was cleaned up", not FileAccess.file_exists(ProjectSettings.globalize_path(asset_uri)))

	# --- ASCII DXF.
	var dxf: Dictionary = Dxf.build_dxf(p)
	var text := str(dxf.get("text", ""))
	var counts: Dictionary = dxf.get("counts", {})
	var layers: Array = dxf.get("layers", [])
	report.call("DXF builds a non-empty R12 drawing", bool(dxf.get("ok", false)) and int(dxf.get("entities", 0)) > 200 and text.length() > 10000 and text.begins_with("0\nSECTION\n") and text.ends_with("0\nEOF\n"), "%d entities" % int(dxf.get("entities", 0)))
	var table_blocks: int = text.count("0\nTABLE\n")
	report.call("DXF text is AC1009 with balanced SECTION/ENDSEC and TABLE/ENDTAB blocks", text.contains("AC1009") and text.count("0\nSECTION\n") == text.count("0\nENDSEC\n") and text.count("0\nSECTION\n") >= 3 and table_blocks == text.count("0\nENDTAB\n") and table_blocks >= 3, "sections=%d tables=%d endtabs=%d" % [text.count("0\nSECTION\n"), table_blocks, text.count("0\nENDTAB\n")])
	report.call("DXF declares the CAD layers", ["A-WALL", "A-DOOR", "A-WIND", "A-FURN", "A-STAIR", "S-FRAME", "S-FOUND", "A-DIMS", "M-E-LEC", "M-E-PLB", "M-E-HVAC"].all(func(l): return layers.has(l)), str(layers))
	report.call("DXF layer table lists M-E-LEC, M-E-PLB and M-E-HVAC", text.contains("M-E-LEC") and text.contains("M-E-PLB") and text.contains("M-E-HVAC"))
	report.call("DXF has entities on walls, doors, windows, furniture, framing, foundation and dimensions", int(counts.get("A-WALL", 0)) > 0 and int(counts.get("A-DOOR", 0)) > 0 and int(counts.get("A-WIND", 0)) > 0 and int(counts.get("A-FURN", 0)) >= 40 and int(counts.get("S-FRAME", 0)) > 50 and int(counts.get("S-FOUND", 0)) > 0 and int(counts.get("A-DIMS", 0)) > 0, str(counts))
	var dxf_path := abs_dir + "/plan.dxf"
	var dxf_ex: Dictionary = Dxf.export_dxf(p, dxf_path)
	report.call("export_dxf writes the file to disk", bool(dxf_ex.get("ok", false)) and FileAccess.file_exists(dxf_path) and int(dxf_ex.get("size", 0)) > 10000, str(dxf_ex))
	report.call("DXF export without framing and foundation works too", bool(Dxf.build_dxf(p, {"include_framing": false, "include_foundation": false}).get("ok", false)) and Dxf.build_dxf(p, {"include_framing": false}).get("counts", {}).get("S-FRAME", 0) == 0)
	report.call("DXF build refuses an empty project", bool(Dxf.build_dxf({}).get("ok", true)) == false)

	# --- SVG / HTML sheet.
	var sheet: Dictionary = Sheet.build_svg(p, {"date": "2026-01-15"})
	var svg := str(sheet.get("svg", ""))
	var tags: Dictionary = sheet.get("tags", {})
	report.call("sheet SVG builds with 14 opening tags, 13 schedule rows and 4 rooms", bool(sheet.get("ok", false)) and tags.size() == 14 and int(sheet.get("openings", 0)) == 13 and int(sheet.get("rooms", 0)) == 4, "tags=%d rows=%d rooms=%d" % [tags.size(), int(sheet.get("openings", 0)), int(sheet.get("rooms", 0))])
	var xml: Dictionary = _svg_elements(svg)
	report.call("sheet SVG is well-formed XML with many elements", bool(xml.get("ok", false)) and svg.begins_with("<svg") and svg.ends_with("</svg>"), str(xml))
	report.call("sheet carries the title block, sheet number, date and disclaimer", svg.contains("Woodland Cabin") and svg.contains("A-101") and svg.contains("NOT FOR CONSTRUCTION") and svg.contains("2026-01-15") and svg.contains("SHEET"))
	report.call("door and window schedule includes D1 and W1 tags", tags.values().has("D1") and tags.values().has("W1") and svg.contains(">D1<") and svg.contains(">W1<"), str(tags.values()))
	report.call("sheet lists the four room names and areas", svg.contains("Bedroom 1") and svg.contains("Kitchen &amp; Living") and svg.contains("Bath") and svg.contains("Bedroom 2") and svg.contains("sq ft"))
	report.call("sheet has a scale bar and north arrow", svg.to_lower().contains("scale") and svg.to_lower().contains("north"))
	var svg_path := abs_dir + "/sheet.svg"
	var html_path := abs_dir + "/sheet.html"
	var svg_ex: Dictionary = Sheet.export_svg(p, svg_path, {"date": "2026-01-15"})
	var html_ex: Dictionary = Sheet.export_html(p, html_path, {"date": "2026-01-15"})
	var html_text: String = FileAccess.get_file_as_string(html_path) if FileAccess.file_exists(html_path) else ""
	report.call("export_svg writes the sheet file", bool(svg_ex.get("ok", false)) and FileAccess.file_exists(svg_path) and int(svg_ex.get("size", 0)) > 20000, str(svg_ex))
	report.call("export_html writes a print-ready page wrapping the SVG", bool(html_ex.get("ok", false)) and html_text.contains("<svg") and html_text.contains("@page") and html_text.contains("A3 landscape"), str(html_ex))
	report.call("sheet export refuses an empty path and an empty project", bool(Sheet.export_svg(p, "").get("ok", true)) == false and bool(Sheet.build_svg({}).get("ok", true)) == false)

	# --- Underlay import and 2-point calibration.
	var img := Image.create(40, 20, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.8, 0.75, 0.6, 1.0))
	var png_path := abs_dir + "/plan-scan.png"
	var png_err: int = img.save_png(png_path)
	report.call("test underlay PNG was written", png_err == OK and FileAccess.file_exists(png_path))
	var up: Dictionary = Underlay.import_image_file(png_path, "selftest-plan")
	var up_path := str(up.get("path", ""))
	report.call("import_image_file copies the image to user://underlays with its size", bool(up.get("ok", false)) and up_path.begins_with("user://underlays/") and FileAccess.file_exists(ProjectSettings.globalize_path(up_path)) and int(up.get("width", 0)) == 40 and int(up.get("height", 0)) == 20, str(up))
	var txt_path := abs_dir + "/notes.txt"
	var tf := FileAccess.open(txt_path, FileAccess.WRITE)
	if tf != null:
		tf.store_string("not an image")
		tf.close()
	var up_bad: Dictionary = Underlay.import_image_file(txt_path, "selftest-text")
	report.call("import_image_file rejects a non-image file", bool(up_bad.get("ok", true)) == false and str(up_bad.get("error", "")) != "", str(up_bad))
	var p_under: Dictionary = p.duplicate(true)
	p_under["underlays"] = [{"id": "u-test", "name": "Scan", "levelId": "main", "path": up_path, "position": [1.0, 2.0], "size": [4.0, 2.0], "rotation": 0.0, "opacity": 0.5, "locked": false}]
	var found: Dictionary = Underlay.find_underlay(p_under, "u-test")
	report.call("find_underlay returns the underlay by id", str(found.get("id", "")) == "u-test" and Underlay.find_underlay(p_under, "nope").is_empty())
	var cal: Dictionary = Underlay.calibration_args(p_under, "u-test", Vector2(1.0, 2.0), Vector2(3.0, 2.0), 4.0)
	var cargs: Dictionary = cal.get("args", {})
	var csize: Array = cargs.get("size", [])
	var cpos: Array = cargs.get("position", [])
	report.call("calibration doubles the underlay for a 2 m plan span vs 4 m real distance", bool(cal.get("ok", false)) and _close(float(cal.get("scale_applied", 0.0)), 2.0, 0.001) and csize.size() == 2 and _close(float(csize[0]), 8.0, 0.001) and _close(float(csize[1]), 4.0, 0.001), str(cal))
	report.call("calibration keeps the first clicked point fixed and marks it calibrated", cpos.size() == 2 and _close(float(cpos[0]), 1.0, 0.001) and _close(float(cpos[1]), 2.0, 0.001) and bool(cargs.get("calibrated", false)), str(cargs))
	var cal_bad: Dictionary = Underlay.calibration_args(p_under, "u-test", Vector2(1.0, 2.0), Vector2(1.0, 2.0), 4.0)
	report.call("calibration rejects two identical points and unknown ids", bool(cal_bad.get("ok", true)) == false and bool(Underlay.calibration_args(p_under, "nope", Vector2(0.0, 0.0), Vector2(1.0, 0.0), 2.0).get("ok", true)) == false)
	_remove_file(up_path)

	# --- Vision trace parser (offline; no network).
	var underlay: Dictionary = {"position": [0.0, 0.0], "size": [10.0, 5.0], "rotation": 0.0}
	var content := "Here is the trace:\n```json\n{\"walls\":[{\"a\":[0.1,0.2],\"b\":[0.9,0.2],\"kind\":\"interior\"}],\"openings\":[{\"kind\":\"door\",\"center\":[0.5,0.2],\"width\":0.9,\"height\":2.1,\"sill\":0.0}]}\n```\n"
	var pv: Dictionary = Vision.parse_response(content, p, underlay)
	var pv_walls: Array = pv.get("walls", [])
	var pv_open: Array = pv.get("openings", [])
	report.call("vision parser extracts a code-fenced JSON reply into preview entities", bool(pv.get("ok", false)) and pv_walls.size() == 1 and pv_open.size() == 1, str(pv.get("error", "")))
	var w0: Dictionary = pv_walls[0] if pv_walls.size() > 0 else {}
	var o0: Dictionary = pv_open[0] if pv_open.size() > 0 else {}
	report.call("preview wall is an orthogonal Wall entity on the main level", str(w0.get("entityType", "")) == "Wall" and str(w0.get("levelId", "")) == "main" and str(w0.get("id", "")).begins_with("ai-wall-") and w0.get("a", []) is Array and w0.get("b", []) is Array and absf(float(w0["a"][1]) - float(w0["b"][1])) < 0.001, str(w0))
	report.call("preview opening is a Door attached to the traced wall", str(o0.get("kind", "")) == "door" and str(o0.get("wallId", "")) == str(w0.get("id", "")) and o0.has("offset") and o0.has("width") and o0.has("height"), str(o0))
	var garbage: Dictionary = Vision.parse_response("I cannot read this plan, sorry.", p, underlay)
	report.call("vision parser rejects text with no JSON", bool(garbage.get("ok", true)) == false and str(garbage.get("error", "")) != "")
	var no_keys: Dictionary = Vision.parse_response("{\"hello\": 1}", p, underlay)
	report.call("vision parser rejects JSON with no walls or openings", bool(no_keys.get("ok", true)) == false)
	var bad_under: Dictionary = Vision.parse_response(content, p, {"position": [0.0, 0.0], "size": [0.0, 0.0]})
	report.call("vision parser needs a placed underlay with a size", bool(bad_under.get("ok", true)) == false)
	var empty_content: Dictionary = Vision.parse_response("", p, underlay)
	report.call("vision parser rejects an empty reply", bool(empty_content.get("ok", true)) == false)

	_remove_tree(abs_dir)
	report.call("interop self-test files were cleaned up", not DirAccess.dir_exists_absolute(abs_dir))
	report.call("interop tests did not touch the demo project", JSON.stringify(Cabin.build()) == snapshot)
