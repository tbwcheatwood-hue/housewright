extends RefCounted
class_name HWGLTFInterop
## Runtime glTF 2.0 interop for Housewright using Godot's GLTFDocument + GLTFState.
##
## - Export: build the house from the project with the structure builder and write a binary
##   .glb of the whole building or only the layers you choose (Blender / Twinmotion ready).
## - Import: read a .glb/.gltf at runtime and bring it into the app as custom furniture. Imported
##   files are copied into user://assets/ and placed through AppState.dispatch_command() so the
##   placement lands on the normal undo stack and is stored in the project JSON as
##   {type: "custom", asset: "user://assets/<file>.glb", ...}.
##
## Everything here works headless (no UI, no SceneTree dependency other than the AppState autoload,
## which is looked up at runtime so -s scripts can call these helpers).

const Builder = preload("res://src/scene/cabin_builder.gd")

const ASSET_DIR := "user://assets"

# ---------------------------------------------------------------------------
# Export
# ---------------------------------------------------------------------------

static func export_glb(project: Dictionary, path: String, opts: Dictionary = {}) -> Dictionary:
	## Writes a binary glTF of the house built from `project`.
	## opts.layer_modes: {"framing": "hide", ...} hides layers ("show" keeps them; ghost = show).
	## opts.roof_off: true omits roof meshes (hw_roof flag), like Build View roof-off.
	## opts.preview: true exports the lighter preview build.
	## Returns {ok, error, path, size, nodes, meshes}.
	var out: Dictionary = {"ok": false, "error": "", "path": "", "size": 0, "nodes": 0, "meshes": 0}
	if path.strip_edges() == "":
		out["error"] = "No output path was given."
		return out
	var parent := Node3D.new()
	parent.name = "ExportParent"
	var res: Dictionary = Builder.build_house(parent, project, {"preview": bool(opts.get("preview", false))})
	var root: Node3D = res.get("root", null) as Node3D
	if root == null:
		parent.free()
		out["error"] = "The house could not be built from this project."
		return out
	var layer_modes: Dictionary = opts.get("layer_modes", {})
	var roof_off: bool = bool(opts.get("roof_off", false))
	if not layer_modes.is_empty() or roof_off:
		_prune_layers(root, layer_modes, roof_off)
	# Detach the root so the temporary parent can be freed without taking the house with it.
	if root.get_parent() != null:
		root.get_parent().remove_child(root)
	root.owner = null
	parent.free()
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err: int = doc.append_from_scene(root, state)
	if err != OK:
		root.free()
		out["error"] = "GLTFDocument could not read the scene (error %d)." % err
		return out
	var abs_path := _abs(path)
	DirAccess.make_dir_recursive_absolute(abs_path.get_base_dir())
	err = doc.write_to_filesystem(state, abs_path)
	var node_count := 0
	var mesh_count := 0
	if state.has_method("get_nodes"):
		node_count = (state.call("get_nodes") as Array).size()
	if state.has_method("get_meshes"):
		mesh_count = (state.call("get_meshes") as Array).size()
	root.free()
	if err != OK:
		out["error"] = "Could not write %s (error %d)." % [abs_path, err]
		return out
	var check: Dictionary = _check_glb(abs_path)
	if not bool(check.get("ok", false)):
		out["error"] = str(check.get("error", "The exported file is not a valid binary glTF."))
		return out
	out["ok"] = true
	out["path"] = abs_path
	out["size"] = int(check.get("size", 0))
	out["nodes"] = node_count
	out["meshes"] = mesh_count
	out["materials"] = int(check.get("materials", 0))
	out["magic"] = str(check.get("magic", ""))
	return out

static func _layer_hidden(layer_modes: Dictionary, layer: String) -> bool:
	if not layer_modes.has(layer):
		return false
	var mode = layer_modes[layer]
	if mode is bool:
		return not bool(mode)
	return str(mode) == "hide"

static func _prune_layers(node: Node, layer_modes: Dictionary, roof_off: bool) -> void:
	## Removes hidden-layer and roof-flagged geometry nodes from the temporary export tree.
	var doomed: Array = []
	for c in node.get_children():
		if c is GeometryInstance3D and c.has_meta("hw_layer"):
			var layer := str(c.get_meta("hw_layer", ""))
			if _layer_hidden(layer_modes, layer) or (roof_off and bool(c.get_meta("hw_roof", false))):
				doomed.append(c)
				continue
		_prune_layers(c, layer_modes, roof_off)
	for c in doomed:
		if c.get_parent() == node:
			node.remove_child(c)
		c.free()

static func _check_glb(abs_path: String) -> Dictionary:
	## Checks the 12-byte GLB header and reads material count from the JSON chunk when present.
	var f := FileAccess.open(abs_path, FileAccess.READ)
	if f == null:
		return {"ok": false, "error": "Could not open %s." % abs_path}
	var header := f.get_buffer(12)
	if header.size() < 12:
		f.close()
		return {"ok": false, "error": "The file is too short to be a binary glTF."}
	var magic := header.slice(0, 4).get_string_from_ascii()
	if magic != "glTF":
		f.close()
		return {"ok": false, "error": "The file does not start with the glTF magic."}
	var materials := 0
	if f.get_length() >= 20:
		f.seek(12)
		var chunk_len := f.get_32()
		var chunk_type := f.get_32()
		if chunk_type == 0x4E4F534A and chunk_len > 0 and chunk_len <= 8000000:
			var json_text := f.get_buffer(chunk_len).get_string_from_utf8()
			var parsed = JSON.parse_string(json_text)
			if parsed is Dictionary:
				var mats = (parsed as Dictionary).get("materials", [])
				if mats is Array:
					materials = (mats as Array).size()
	f.close()
	var size := FileAccess.get_file_as_bytes(abs_path).size()
	return {"ok": true, "size": size, "magic": magic, "materials": materials}

# ---------------------------------------------------------------------------
# Import
# ---------------------------------------------------------------------------

static func import_glb(path: String) -> Dictionary:
	## Loads a .glb/.gltf and returns {ok, error, root, bounds, mesh_count, name}.
	## The caller owns `root` (it is not added to the SceneTree). Free it when done.
	var out: Dictionary = {"ok": false, "error": "", "root": null, "bounds": AABB(), "mesh_count": 0, "name": ""}
	var abs_path := _abs(path)
	if abs_path == "" or not FileAccess.file_exists(abs_path):
		out["error"] = "File not found: %s" % path
		return out
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err: int = doc.append_from_file(abs_path, state)
	if err != OK:
		out["error"] = "Could not read glTF file %s (error %d)." % [path, err]
		return out
	var node: Node = doc.generate_scene(state)
	if node == null:
		out["error"] = "glTF file %s has no scene." % path
		return out
	var root3d: Node3D = node as Node3D
	if root3d == null:
		var wrap := Node3D.new()
		wrap.name = "GLB"
		wrap.add_child(node)
		root3d = wrap
	var box_res: Dictionary = _scene_aabb(root3d)
	out["ok"] = true
	out["root"] = root3d
	out["bounds"] = box_res.get("box", AABB())
	out["mesh_count"] = _count_meshes(root3d)
	out["name"] = root3d.name
	return out

static func import_furniture(asset_path: String, display_name: String = "") -> Dictionary:
	## Validates a model, copies it into user://assets/ and returns the placement data:
	## {ok, error, asset, name, width, depth, height, bounds, mesh_count}.
	var out: Dictionary = {"ok": false, "error": "", "asset": "", "name": "", "width": 0.0, "depth": 0.0, "height": 0.0, "bounds": AABB(), "mesh_count": 0}
	var src_abs := _abs(asset_path)
	if src_abs == "" or not FileAccess.file_exists(src_abs):
		out["error"] = "File not found: %s" % asset_path
		return out
	var ext := src_abs.get_extension().to_lower()
	if not ["glb", "gltf"].has(ext):
		out["error"] = "Only .glb and .gltf files can be imported (got .%s)." % ext
		return out
	var check: Dictionary = import_glb(src_abs)
	if not bool(check.get("ok", false)):
		out["error"] = str(check.get("error", "The glTF file could not be read."))
		return out
	var check_root = check.get("root", null)
	if check_root != null and check_root is Node:
		(check_root as Node).free()
	# Destination name: a safe slug of the source file name, same extension.
	var base := src_abs.get_file().get_basename().to_lower()
	var safe := ""
	for i in base.length():
		var ch := base[i]
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "-" or ch == "_":
			safe += ch
		elif ch == " " or ch == ".":
			safe += "-"
	while safe.contains("--"):
		safe = safe.replace("--", "-")
	safe = safe.strip_edges().trim_prefix("-").trim_suffix("-")
	if safe == "":
		safe = "imported-model"
	var dest_abs := _abs(ASSET_DIR).path_join("%s.%s" % [safe, ext])
	DirAccess.make_dir_recursive_absolute(dest_abs.get_base_dir())
	if src_abs != dest_abs:
		var copy_err: int = DirAccess.copy_absolute(src_abs, dest_abs)
		if copy_err != OK:
			out["error"] = "Could not copy the model into the Housewright assets folder (error %d)." % copy_err
			return out
		if ext == "gltf":
			_copy_external_refs(src_abs, dest_abs)
	# Read the stored copy back so a broken copy is reported now, not at render time.
	var stored: Dictionary = import_glb(dest_abs)
	if not bool(stored.get("ok", false)):
		out["error"] = "The copied model could not be read back: %s" % str(stored.get("error", ""))
		return out
	var stored_root = stored.get("root", null)
	if stored_root != null and stored_root is Node:
		(stored_root as Node).free()
	var sb: AABB = stored.get("bounds", AABB())
	var nm := display_name.strip_edges()
	if nm == "":
		nm = src_abs.get_file().get_basename().capitalize()
	out["ok"] = true
	out["asset"] = "%s/%s.%s" % [ASSET_DIR, safe, ext]
	out["name"] = nm
	out["width"] = snappedf(sb.size.x, 0.001) if sb.size.x > 0.001 else 0.6
	out["depth"] = snappedf(sb.size.z, 0.001) if sb.size.z > 0.001 else 0.6
	out["height"] = snappedf(sb.size.y, 0.001) if sb.size.y > 0.001 else 0.6
	out["bounds"] = sb
	out["mesh_count"] = int(stored.get("mesh_count", 0))
	return out

static func _copy_external_refs(src_abs: String, dest_abs: String) -> void:
	## Copies sibling buffers and images referenced by a .gltf JSON (relative URIs only).
	var text := FileAccess.get_file_as_string(src_abs)
	var parsed = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return
	for key in ["buffers", "images"]:
		var items = (parsed as Dictionary).get(key, [])
		if not (items is Array):
			continue
		for item in (items as Array):
			if not (item is Dictionary):
				continue
			var uri := str((item as Dictionary).get("uri", ""))
			if uri == "" or uri.begins_with("data:") or uri.begins_with("/") or uri.contains("://") or uri.contains(".."):
				continue
			var from_path := src_abs.get_base_dir().path_join(uri)
			var to_path := dest_abs.get_base_dir().path_join(uri)
			if FileAccess.file_exists(from_path):
				DirAccess.make_dir_recursive_absolute(to_path.get_base_dir())
				DirAccess.copy_absolute(from_path, to_path)

static func place_imported_furniture(asset_path: String, display_name: String, position: Array, rotation: float = 0.0, elevation: float = 0.0, level_id: String = "") -> Dictionary:
	## Imports the model (if needed) and places it as custom furniture through AppState, so the
	## placement is undoable and saved in the project JSON.
	var imported: Dictionary = import_furniture(asset_path, display_name)
	if not bool(imported.get("ok", false)):
		return {"ok": false, "error": str(imported.get("error", "Import failed.")), "detail": {}}
	var st = _app_state()
	if st == null:
		return {"ok": false, "error": "The app state is not available.", "detail": {}}
	var args: Dictionary = {
		"type": "custom",
		"asset": str(imported["asset"]),
		"name": str(imported["name"]),
		"width": float(imported["width"]),
		"depth": float(imported["depth"]),
		"height": float(imported["height"]),
		"position": position,
		"rotation": rotation,
		"elevation": elevation,
		"material": "oak-furniture",
	}
	if level_id != "":
		args["levelId"] = level_id
	var res = st.dispatch_command("place_furniture", args)
	if res is Dictionary:
		var out: Dictionary = res
		var detail: Dictionary = out.get("detail", {})
		detail["asset"] = str(imported["asset"])
		out["detail"] = detail
		return out
	return {"ok": false, "error": "The furniture command failed.", "detail": {}}

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

static func _abs(path: String) -> String:
	if path.begins_with("res://") or path.begins_with("user://"):
		return ProjectSettings.globalize_path(path)
	return path

static func _app_state():
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null("AppState")

static func _scene_aabb(root: Node) -> Dictionary:
	var out: Dictionary = {"has": false, "box": AABB()}
	_collect_aabb(root, Transform3D.IDENTITY, out)
	return out

static func _collect_aabb(node: Node, parent_xf: Transform3D, out: Dictionary) -> void:
	var xf: Transform3D = parent_xf
	if node is Node3D:
		xf = parent_xf * (node as Node3D).transform
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			_merge_box(out, xf * mi.mesh.get_aabb())
	elif node is MultiMeshInstance3D:
		var mmi := node as MultiMeshInstance3D
		if mmi.multimesh != null:
			_merge_box(out, xf * mmi.multimesh.get_aabb())
	for c in node.get_children():
		_collect_aabb(c, xf, out)

static func _merge_box(out: Dictionary, box: AABB) -> void:
	if not bool(out.get("has", false)):
		out["has"] = true
		out["box"] = box
	else:
		out["box"] = (out["box"] as AABB).merge(box)

static func _count_meshes(node: Node) -> int:
	var n := 0
	if node is MeshInstance3D:
		n += 1
	elif node is MultiMeshInstance3D:
		n += 1
	for c in node.get_children():
		n += _count_meshes(c)
	return n
