extends Control
class_name HWSceneView
## The single 3D viewport: Forward+ rendering, procedural PBR materials, three lighting presets,
## layer clipping/ghosting/isolate, first-person collision, orbit controls, cutaway reveal and
## verified PNG capture.
##
## This file is the thin coordinator. The work lives in dedicated helpers:
## - camera_rig.gd (HWCameraRig): orbit, first-person walk and pose transitions
## - section_cut.gd (HWSectionCut): section shader globals and the scripted cutaway reveal
## - capture_pipeline.gd (HWCapturePipeline): verified clean-frame PNG capture
## The house is built and updated through an incremental HWStructureBuilder session (per-level,
## per-subsystem dirty flags), so moving one wall does not rebuild untouched roofs or foundations.
## The forest environment stays cached and only rebuilds when the site changes.

signal camera_moved(pose: Dictionary)
signal object_picked(kind: String, id: String)
signal cutaway_finished
signal photo_exported(result: Dictionary)

const Schema = preload("res://src/core/schema.gd")
const Geometry = preload("res://src/core/geometry.gd")
const Layers = preload("res://src/core/layers.gd")
const CabinBuilder = preload("res://src/scene/cabin_builder.gd")
const EnvironmentArt = preload("res://src/scene/environment.gd")
const Mats = preload("res://src/scene/materials.gd")
const Collision = preload("res://src/walkthrough/collision.gd")
const CameraRig = preload("res://src/scene/camera_rig.gd")
const SectionCut = preload("res://src/scene/section_cut.gd")
const CaptureScript = preload("res://src/scene/capture_pipeline.gd")
const ClashDetector = preload("res://src/core/clash_detector.gd")

var project: Dictionary = {}
var preview_project: Dictionary = {}
var build: Dictionary = {}
var view: Dictionary = {}
var selection: Dictionary = {"kind": "", "id": ""}
var workspace: String = "plan"
var input_enabled: bool = true
var collision_world: Dictionary = {}

var container: SubViewportContainer
var viewport: SubViewport
var world_root: Node3D
var env_parent: Node3D
var house_parent: Node3D
var preview_parent: Node3D
var lights_root: Node3D
var world_env: WorldEnvironment
var env: Environment
var sky_mat: ProceduralSkyMaterial
var sun: DirectionalLight3D
var camera: Camera3D
var cam_attr: CameraAttributesPractical
var probe: ReflectionProbe

var house_result: Dictionary = {}
var env_result: Dictionary = {}
var house_meshes: Array = []
var env_meshes: Array = []
var interior_lights: Array = []
var missing_parts: Array = []

# Helpers.
var _rig: HWCameraRig
var _section_cut: HWSectionCut
var _capture: HWCapturePipeline

# Incremental builder sessions: one for the real project, one for drag previews.
var _full_session = null
var _preview_session = null

# Pending preview and perf.
var _pending_preview: bool = false
var _last_preview_ms: int = 0
var _last_site_sig: String = ""
var _frame_times: Array = []
var _frame_last_usec: int = 0
var _stats := {"frames": 0}
var _preview_active: bool = false

# MEP clash overlay markers (Phase 3C): unshaded rings under World/ClashMarkers, never in
# house_meshes or picking. Toggled through AppState.ui["clashOverlay"].
var _clash_root: Node3D
var _clash_enabled: bool = false
var _clash_diags: Array = []
var _clash_sig: String = ""
var _clash_mats: Dictionary = {}

# Capture flags live in the capture pipeline; these read-only views keep the settings code terse.
var _photo_busy: bool:
	get:
		return _capture.busy
var _capture_override: bool:
	get:
		return _capture.capture_override
var _capture_photo: Dictionary:
	get:
		return _capture.capture_settings

func _ready() -> void:
	UIKit_full(self)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	_rig = CameraRig.new()
	_section_cut = SectionCut.new()
	_capture = CaptureScript.new()
	_setup_nodes()
	_rig.setup(camera, self)
	_capture.setup(viewport, container)
	_capture.on_state_change = _refresh_capture_state
	_capture.on_exported = _on_photo_exported
	_connect_state()
	_sync_all()
	set_process(true)

func _exit_tree() -> void:
	_dispose_session(_full_session)
	_full_session = null
	_dispose_session(_preview_session)
	_preview_session = null

static func UIKit_full(c: Control) -> void:
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _setup_nodes() -> void:
	container = SubViewportContainer.new()
	container.stretch = true
	container.stretch_shrink = 1
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIKit_full(container)
	add_child(container)
	viewport = SubViewport.new()
	viewport.name = "Scene3D"
	viewport.own_world_3d = true
	viewport.transparent_bg = false
	viewport.handle_input_locally = false
	viewport.gui_disable_input = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.msaa_3d = Viewport.MSAA_2X
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	viewport.use_debanding = true
	viewport.positional_shadow_atlas_size = 2048
	viewport.size = Vector2i(1280, 800)
	container.add_child(viewport)

	world_root = Node3D.new()
	world_root.name = "World"
	viewport.add_child(world_root)
	env_parent = Node3D.new()
	env_parent.name = "Environment"
	world_root.add_child(env_parent)
	house_parent = Node3D.new()
	house_parent.name = "House"
	world_root.add_child(house_parent)
	preview_parent = Node3D.new()
	preview_parent.name = "PreviewHouse"
	preview_parent.visible = false
	world_root.add_child(preview_parent)
	_clash_root = Node3D.new()
	_clash_root.name = "ClashMarkers"
	world_root.add_child(_clash_root)
	lights_root = Node3D.new()
	lights_root.name = "Lights"
	world_root.add_child(lights_root)

	env = Environment.new()
	sky_mat = ProceduralSkyMaterial.new()
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 1.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.glow_enabled = true
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	world_env = WorldEnvironment.new()
	world_env.environment = env
	world_root.add_child(world_env)

	camera = Camera3D.new()
	camera.near = 0.055
	camera.far = 190.0
	camera.current = true
	cam_attr = CameraAttributesPractical.new()
	camera.attributes = cam_attr
	world_root.add_child(camera)

	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 38.0
	sun.directional_shadow_split_1 = 0.08
	sun.directional_shadow_split_2 = 0.2
	sun.directional_shadow_split_3 = 0.45
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_fade_start = 0.85
	sun.shadow_bias = 0.035
	sun.shadow_normal_bias = 1.6
	sun.shadow_blur = 1.4
	sun.light_angular_distance = 0.9
	sun.light_volumetric_fog_energy = 1.2
	world_root.add_child(sun)

	probe = ReflectionProbe.new()
	probe.position = Vector3(1.2, 2.4, 1.0)
	probe.size = Vector3(11.0, 3.6, 6.4)
	probe.interior = true
	probe.box_projection = true
	probe.intensity = 0.8
	probe.blend_distance = 1.0
	probe.max_distance = 30.0
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	world_root.add_child(probe)

func _connect_state() -> void:
	AppState.project_changed.connect(_on_project_changed)
	AppState.build_changed.connect(_on_build_changed)
	AppState.view_changed.connect(_on_view_changed)
	AppState.selection_changed.connect(_on_selection_changed)
	AppState.workspace_changed.connect(_on_workspace_changed)
	AppState.camera_requested.connect(_on_camera_requested)
	AppState.state_changed.connect(_on_ui_state_changed)

func _sync_all() -> void:
	project = AppState.project.duplicate(true)
	preview_project = AppState.preview.duplicate(true) if not AppState.preview.is_empty() else {}
	build = AppState.build.duplicate(true)
	view = AppState.view.duplicate(true)
	selection = AppState.selection.duplicate(true)
	workspace = AppState.workspace
	_rig.mode = str(view.get("cameraMode", "orbit"))
	_rebuild_env(true)
	_rebuild_house(project, false)
	_rebuild_lights(project)
	_apply_view_settings()
	_apply_layer_state()
	_sync_clash_overlay()
	if not AppState.camera_request.is_empty():
		_handle_camera_request(AppState.camera_request)
	else:
		var cam := Geometry.find_camera(project, str(project.get("planCameraId", "cam-plan")))
		if not cam.is_empty():
			apply_camera_pose({"position": cam.get("position", []), "target": cam.get("target", []), "fov": cam.get("fov", 50.0)}, 0.0, true, "orbit", str(cam.get("id", "")))

# ---------------------------------------------------------------------------
# Project, environment and house lifecycle
# ---------------------------------------------------------------------------

func _site_signature(p: Dictionary) -> String:
	return JSON.stringify(p.get("site", {})) + "|" + str(p.get("displayUnits", "")) + "|" + str(p.get("environmentPreset", "woodland"))

func _rebuild_env(force: bool = false) -> void:
	# Theme + site preset are render-time selections from the project metadata.
	Mats.set_theme(str(project.get("materialTheme", Mats.current_theme())))
	var sig := _site_signature(project)
	if not force and sig == _last_site_sig and not env_result.is_empty():
		return
	_last_site_sig = sig
	env_result = EnvironmentArt.build_environment(env_parent, project)
	env_meshes.clear()
	_collect_env(env_result.get("root", env_parent), env_meshes)

func _collect_env(node: Node, out: Array) -> void:
	for c in node.get_children():
		if c is GeometryInstance3D and c.has_meta("hw_layer"):
			out.append(c)
		_collect_env(c, out)

func _dispose_session(session) -> void:
	if session != null and is_instance_valid(session) and session.has_method("dispose"):
		session.dispose()

func _rebuild_house(p: Dictionary, preview_mode: bool) -> void:
	## Updates the house meshes. The real project keeps a long-lived builder session that
	## rebuilds only the levels/subsystems whose inputs changed. Drag previews use a second
	## session on their own parent, so both can stay warm at the same time.
	Mats.set_theme(str(p.get("materialTheme", Mats.current_theme())))
	var res: Dictionary = {}
	if preview_mode:
		if _preview_session == null:
			_preview_session = CabinBuilder.begin_session(preview_parent, p, {"preview": true})
			res = _preview_session.last_result() if _preview_session != null else {}
		else:
			res = _preview_session.update(p, {"preview": true})
		preview_parent.visible = true
		house_parent.visible = false
	else:
		if _preview_session != null:
			_dispose_session(_preview_session)
			_preview_session = null
		preview_parent.visible = false
		house_parent.visible = true
		if _full_session == null:
			_full_session = CabinBuilder.begin_session(house_parent, p, {})
			res = _full_session.last_result() if _full_session != null else {}
		else:
			res = _full_session.update(p)
	if res == null or res.is_empty():
		res = {"root": null, "pickables": [], "all_meshes": [], "missing_parts": []}
	house_result = res
	house_meshes = res.get("all_meshes", [])
	missing_parts = res.get("missing_parts", [])
	collision_world = Collision.build(p)
	_apply_layer_state()

func _rebuild_lights(p: Dictionary) -> void:
	for c in lights_root.get_children():
		lights_root.remove_child(c)
		c.free()
	interior_lights.clear()
	var fy: float = Schema.FLOOR_Y
	# Warm fixtures driven by the project furniture (pendants and floor lamps).
	for item in p.get("furniture", []):
		var t := str(item.get("type", ""))
		var pos2: Array = item.get("position", [0.0, 0.0])
		var px: float = float(pos2[0])
		var pz: float = float(pos2[1])
		if t == "pendant":
			_add_light("pendant", 1.0, Vector3(px, fy + float(item.get("elevation", 1.9)) + 0.06, pz), 4.8, false)
		elif t == "floor-lamp":
			_add_light("floor", 1.0, Vector3(px, fy + float(item.get("height", 1.55)) - 0.16, pz), 4.2, false)
	# Soft ceiling and room fills at fixed positions that read well in every preset.
	_add_light("ceiling", 0.35, Vector3(2.6, fy + 3.25, 1.5), 6.0, false)
	_add_light("ceiling", 0.30, Vector3(-4.6, fy + 3.35, 1.6), 5.5, false)
	_add_light("ceiling", 0.28, Vector3(-5.0, fy + 2.55, -2.3), 4.2, false)
	_add_light("ceiling", 0.32, Vector3(3.3, fy + 2.55, -2.2), 4.6, false)
	_add_light("ceiling", 0.24, Vector3(-1.8, fy + 2.4, -2.3), 3.6, false)
	_add_light("fill", 0.42, Vector3(2.2, fy + 2.5, 1.3), 8.5, false)
	_add_light("fill", 0.22, Vector3(-4.5, fy + 2.1, 1.3), 6.0, false)
	# Deck and path warmth for the night preset.
	_add_light("deck", 1.0, Vector3(-3.6, 2.05, 6.0), 5.0, false)
	_add_light("deck", 1.0, Vector3(3.6, 2.05, 6.0), 5.0, false)
	_add_light("deck", 1.0, Vector3(0.2, 2.9, 4.25), 4.4, false)

func _add_light(kind: String, base_energy: float, pos: Vector3, rng: float, shadows: bool) -> void:
	var l := OmniLight3D.new()
	l.position = pos
	l.omni_range = rng
	l.omni_attenuation = 1.15
	l.light_color = Color(1.0, 0.68, 0.4)
	l.light_energy = base_energy
	l.light_specular = 0.55
	l.shadow_enabled = shadows
	l.light_volumetric_fog_energy = 0.55
	l.set_meta("hw_light_kind", kind)
	l.set_meta("hw_base_energy", base_energy)
	lights_root.add_child(l)
	interior_lights.append(l)

func _on_project_changed(reason: String) -> void:
	if reason == "preview":
		preview_project = AppState.preview.duplicate(true) if not AppState.preview.is_empty() else {}
		_pending_preview = true
		_last_preview_ms = 0
		return
	project = AppState.project.duplicate(true)
	preview_project = {}
	_pending_preview = false
	var was_preview := _preview_active
	_preview_active = false
	_rebuild_env(reason == "load")
	_rebuild_house(project, false)
	_rebuild_lights(project)
	_sync_clash_overlay()
	if was_preview:
		_apply_view_settings()

func _on_build_changed() -> void:
	build = AppState.build.duplicate(true)
	_apply_layer_state()

func _on_view_changed() -> void:
	view = AppState.view.duplicate(true)
	_rig.on_view_changed(str(view.get("cameraMode", "orbit")))
	_apply_view_settings()
	_apply_layer_state()

func _on_selection_changed() -> void:
	selection = AppState.selection.duplicate(true)
	_apply_layer_state()

func _on_workspace_changed(ws: String) -> void:
	workspace = ws
	_apply_layer_state()
	_apply_view_settings()

func _on_camera_requested(req: Dictionary) -> void:
	_handle_camera_request(req)

func _handle_camera_request(req: Dictionary) -> void:
	if req.is_empty():
		return
	var pose: Dictionary = req.get("pose", {})
	if pose.is_empty():
		return
	apply_camera_pose(pose, float(req.get("duration", 0.0)), bool(req.get("immediate", false)), str(req.get("mode", "orbit")), str(req.get("bookmarkId", "")))

# ---------------------------------------------------------------------------
# Layer visibility, clipping, ghosting, fade and selection
# ---------------------------------------------------------------------------

func _local_build() -> Dictionary:
	return _section_cut.reveal_build(build, Schema.default_build()["section"])

func _apply_layer_state() -> void:
	if world_root == null:
		return
	var b := _local_build()
	SectionCut.apply_globals(b)
	var eff_quality := "edit" if _preview_active else str(view.get("quality", "showcase"))
	var wind_on: bool = (not bool(view.get("reducedMotion", false))) and eff_quality != "edit" and not _capture_override and not _section_cut.active
	RenderingServer.global_shader_parameter_set("hw_wind", 1.0 if wind_on else 0.0)
	var eff_layers := Layers.effective_layers(b)
	var sel_id := str(selection.get("id", ""))
	for m in house_meshes:
		if not is_instance_valid(m):
			continue
		var layer := str(m.get_meta("hw_layer", ""))
		var eff: Dictionary = eff_layers.get(layer, {"alpha": 0.0, "role": 0, "ghost": false, "mode": "hide"})
		var alpha: float = float(eff.get("alpha", 0.0))
		var visible: bool = alpha > 0.008
		# MEP sub-layers: a services mesh with meta hw_system hides with its sub-layer.
		if visible and layer == "services" and m.has_meta("hw_system"):
			if not Layers.mep_visible(b, str(m.get_meta("hw_system", ""))):
				visible = false
		if visible and bool(b.get("roofOff", false)) and bool(m.get_meta("hw_roof", false)):
			visible = false
		m.visible = visible
		if not visible:
			continue
		var mid := str(m.get_meta("hw_id", ""))
		_set_instance(m, float(eff.get("role", 0.0)), bool(eff.get("ghost", false)), alpha, sel_id != "" and mid == sel_id)
	for m in env_meshes:
		if not is_instance_valid(m):
			continue
		var eff2: Dictionary = eff_layers.get("site", {"alpha": 1.0, "role": 0, "ghost": false})
		var alpha2: float = float(eff2.get("alpha", 0.0))
		m.visible = alpha2 > 0.008
		if m.visible:
			_set_instance(m, 0.0, bool(eff2.get("ghost", false)), alpha2, false)

# ---------------------------------------------------------------------------
# MEP clash overlay (Phase 3C)
# ---------------------------------------------------------------------------

func _clash_signature() -> String:
	var p: Dictionary = project
	return JSON.stringify(p.get("mepNodes", [])) + "|" + JSON.stringify(p.get("mepRuns", [])) + "|" + JSON.stringify(p.get("walls", [])) + "|" + JSON.stringify(p.get("openings", [])) + "|" + JSON.stringify(p.get("roofs", [])) + "|" + JSON.stringify(p.get("levels", []))

func _on_ui_state_changed() -> void:
	## State changes also carry view flags such as AppState.ui["clashOverlay"].
	if not bool(AppState.ui.get("clashOverlay", false)) and not _clash_enabled:
		return
	_sync_clash_overlay()

func _sync_clash_overlay() -> void:
	if _clash_root == null:
		return
	var want: bool = bool(AppState.ui.get("clashOverlay", false))
	if not want:
		if _clash_enabled or not _clash_diags.is_empty() or _clash_root.get_child_count() > 0:
			set_clash_overlay(false, [])
		return
	var sig: String = _clash_signature()
	if _clash_enabled and sig == _clash_sig:
		return
	_clash_sig = sig
	set_clash_overlay(true, ClashDetector.detect(project))

func set_clash_overlay(enabled: bool, clashes: Array = []) -> void:
	## Shows or hides 3D clash markers (small unshaded rings at each clash point). The markers
	## live under World/ClashMarkers and are never part of house_meshes or picking.
	_clash_enabled = enabled
	_clash_diags = clashes.duplicate()
	_rebuild_clash_markers()

func clash_marker_count() -> int:
	return _clash_root.get_child_count() if _clash_root != null else 0

func _clash_marker_material(severity: String) -> StandardMaterial3D:
	var key := "error" if severity == "error" else "warning"
	if _clash_mats.has(key):
		return _clash_mats[key]
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.no_depth_test = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(0.78, 0.26, 0.16) if key == "error" else Color(0.95, 0.62, 0.2)
	mat.disable_receive_shadows = true
	_clash_mats[key] = mat
	return mat

func _rebuild_clash_markers() -> void:
	if _clash_root == null:
		return
	for c in _clash_root.get_children():
		_clash_root.remove_child(c)
		c.free()
	if not _clash_enabled:
		return
	for c_v in _clash_diags:
		if not (c_v is Dictionary):
			continue
		var c: Dictionary = c_v
		var wp = c.get("world_point", null)
		if not (wp is Vector3):
			continue
		var ring := TorusMesh.new()
		ring.inner_radius = 0.085
		ring.outer_radius = 0.135
		ring.rings = 16
		ring.ring_segments = 8
		var marker := MeshInstance3D.new()
		marker.mesh = ring
		marker.material_override = _clash_marker_material(str(c.get("severity", "warning")))
		marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		marker.position = wp as Vector3
		marker.set_meta("hw_clash_id", str(c.get("id", "")))
		_clash_root.add_child(marker)


func _set_instance(m: GeometryInstance3D, role: float, ghost: bool, alpha: float, selected: bool) -> void:
	## Per-node instance uniforms work for MeshInstance3D and MultiMeshInstance3D in Godot 4.8,
	## so a MultiMesh batch of framing members or boards is controlled as one tagged mesh.
	m.set_instance_shader_parameter("hw_role", role)
	m.set_instance_shader_parameter("hw_ghost", 1.0 if ghost else 0.0)
	m.set_instance_shader_parameter("hw_alpha", 1.0 if ghost else clampf(alpha, 0.0, 1.0))
	m.set_instance_shader_parameter("hw_selected", 1.0 if selected else 0.0)

# ---------------------------------------------------------------------------
# View settings: lighting presets, atmosphere, effects and quality
# ---------------------------------------------------------------------------

func _light_profile(preset: String) -> Dictionary:
	match preset:
		"daylight":
			return {
				"sky_top": Color(0.2, 0.4, 0.66), "sky_horizon": Color(0.72, 0.82, 0.88), "sky_energy": 1.0,
				"ground_bottom": Color(0.16, 0.18, 0.12), "ground_horizon": Color(0.58, 0.62, 0.52),
				"sun_dir": Vector3(-0.42, -0.72, -0.55), "sun_color": Color(1.0, 0.95, 0.86), "sun_energy": 2.7,
				"ambient_energy": 0.85, "ambient_color": Color(0.7, 0.78, 0.86), "exposure": 0.93, "white": 5.2,
				"fog_color": Color(0.66, 0.74, 0.78), "fog_density": 0.0022, "vol_density": 0.006, "vol_color": Color(0.8, 0.88, 0.95),
				"sun_vol": 0.55, "glow": 0.4, "ssao": 1.35, "contrast": 1.04, "saturation": 1.03,
				"lights": {"pendant": 0.28, "ceiling": 0.2, "floor": 0.25, "fill": 0.45, "deck": 0.2},
			}
		"night":
			return {
				"sky_top": Color(0.018, 0.032, 0.08), "sky_horizon": Color(0.10, 0.14, 0.24), "sky_energy": 1.0,
				"ground_bottom": Color(0.02, 0.03, 0.04), "ground_horizon": Color(0.07, 0.10, 0.16),
				"sun_dir": Vector3(0.36, -0.55, -0.6), "sun_color": Color(0.5, 0.64, 0.95), "sun_energy": 0.6,
				"ambient_energy": 0.36, "ambient_color": Color(0.24, 0.32, 0.55), "exposure": 1.18, "white": 5.5,
				"fog_color": Color(0.08, 0.12, 0.2), "fog_density": 0.005, "vol_density": 0.008, "vol_color": Color(0.28, 0.38, 0.62),
				"sun_vol": 0.3, "glow": 0.95, "ssao": 1.0, "contrast": 1.04, "saturation": 1.02,
				"lights": {"pendant": 4.6, "ceiling": 1.5, "floor": 3.4, "fill": 1.6, "deck": 3.8},
			}
		_:
			return {
				"sky_top": Color(0.2, 0.31, 0.46), "sky_horizon": Color(0.98, 0.62, 0.36), "sky_energy": 1.05,
				"ground_bottom": Color(0.07, 0.09, 0.065), "ground_horizon": Color(0.62, 0.42, 0.26),
				"sun_dir": Vector3(0.82, -0.3, -0.5), "sun_color": Color(1.0, 0.6, 0.31), "sun_energy": 3.0,
				"ambient_energy": 0.68, "ambient_color": Color(0.72, 0.64, 0.58), "exposure": 1.0, "white": 5.4,
				"fog_color": Color(0.86, 0.58, 0.35), "fog_density": 0.0038, "vol_density": 0.0095, "vol_color": Color(0.98, 0.72, 0.48),
				"sun_vol": 1.55, "glow": 0.6, "ssao": 1.5, "contrast": 1.06, "saturation": 1.04,
				"lights": {"pendant": 1.25, "ceiling": 0.4, "floor": 1.35, "fill": 0.4, "deck": 0.6},
			}

func _apply_view_settings() -> void:
	if env == null:
		return
	var reduced := bool(view.get("reducedMotion", false))
	var quality := "edit" if _preview_active else str(view.get("quality", "showcase"))
	if _capture_override:
		quality = "capture"
	var lighting := str(view.get("lighting", "golden"))
	if workspace == "plan":
		lighting = "daylight"
	var effects: Dictionary = view.get("effects", {})
	var photo: Dictionary = _capture_photo if _capture_override else view.get("photo", {})
	var photo_active: bool = bool(view.get("photoMode", false)) or _capture_override
	var prof := _light_profile(lighting)
	var hi_q: bool = quality != "edit"
	var capture_q: bool = quality == "capture"

	# --- Sky and environment.
	sky_mat.sky_top_color = prof["sky_top"]
	sky_mat.sky_horizon_color = prof["sky_horizon"]
	sky_mat.sky_curve = 0.11
	sky_mat.sky_energy_multiplier = float(prof["sky_energy"])
	sky_mat.ground_bottom_color = prof["ground_bottom"]
	sky_mat.ground_horizon_color = prof["ground_horizon"]
	sky_mat.ground_curve = 0.04
	sky_mat.sun_angle_max = 26.0
	sky_mat.sun_curve = 0.18
	env.background_energy_multiplier = float(prof["sky_energy"])
	env.ambient_light_color = prof["ambient_color"]
	env.ambient_light_energy = float(prof["ambient_energy"])
	env.ambient_light_sky_contribution = 0.65
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = float(prof["white"])
	var exposure_offset: float = float(photo.get("exposure", 0.0)) if photo_active else 0.0
	env.tonemap_exposure = float(prof["exposure"]) + exposure_offset
	env.adjustment_enabled = true
	env.adjustment_brightness = 1.0
	env.adjustment_contrast = float(prof["contrast"])
	env.adjustment_saturation = float(prof["saturation"])

	# --- Effects, each with an independent toggle.
	env.ssao_enabled = bool(effects.get("ao", true)) and hi_q
	env.ssao_radius = 0.9
	env.ssao_intensity = float(prof["ssao"])
	env.ssao_power = 1.55
	env.ssao_detail = 0.55
	env.ssao_horizon = 0.06
	env.ssao_sharpness = 0.98
	env.ssao_light_affect = 0.18
	env.glow_enabled = bool(effects.get("bloom", true))
	env.glow_intensity = float(prof["glow"]) * (1.15 if capture_q else 1.0)
	env.glow_strength = 0.95
	env.glow_bloom = 0.055
	env.glow_hdr_threshold = 1.12
	env.glow_hdr_scale = 1.7
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.ssr_enabled = bool(effects.get("reflections", true)) and hi_q
	env.ssr_max_steps = 80 if capture_q else 56
	env.ssr_fade_in = 0.12
	env.ssr_fade_out = 2.0
	env.ssr_depth_tolerance = 0.22
	env.fog_enabled = bool(effects.get("fog", true))
	env.fog_light_color = prof["fog_color"]
	env.fog_light_energy = 0.85
	env.fog_density = float(prof["fog_density"]) * (1.2 if hi_q else 0.7)
	env.fog_sky_affect = 0.22
	env.fog_aerial_perspective = 0.25
	env.volumetric_fog_enabled = bool(effects.get("lightShafts", true)) and bool(effects.get("fog", true)) and hi_q
	env.volumetric_fog_density = float(prof["vol_density"]) * (1.15 if capture_q else 1.0)
	env.volumetric_fog_albedo = prof["vol_color"]
	env.volumetric_fog_emission = Color(0.0, 0.0, 0.0)
	env.volumetric_fog_anisotropy = 0.55
	env.volumetric_fog_length = 58.0
	env.volumetric_fog_detail_spread = 1.6
	env.volumetric_fog_ambient_inject = 0.35
	env.volumetric_fog_sky_affect = 0.15
	env.volumetric_fog_temporal_reprojection_enabled = true
	env.volumetric_fog_temporal_reprojection_amount = 0.85
	probe.visible = bool(effects.get("reflections", true))
	probe.intensity = 0.9 if hi_q else 0.5
	if probe.visible:
		probe.update_mode = ReflectionProbe.UPDATE_ONCE

	# --- Sun / moon.
	sun.shadow_enabled = bool(effects.get("shadows", true))
	sun.light_color = prof["sun_color"]
	sun.light_energy = float(prof["sun_energy"])
	sun.light_volumetric_fog_energy = float(prof["sun_vol"]) * (1.3 if capture_q else 1.0)
	sun.directional_shadow_max_distance = 40.0 if hi_q else 26.0
	sun.directional_shadow_blend_splits = true
	var dir: Vector3 = (prof["sun_dir"] as Vector3).normalized()
	sun.look_at_from_position(Vector3.ZERO, dir, Vector3.UP)

	# --- Interior lights driven by the preset.
	var lp: Dictionary = prof["lights"]
	for l in interior_lights:
		if not is_instance_valid(l):
			continue
		var kind := str(l.get_meta("hw_light_kind", "fill"))
		l.light_energy = float(l.get_meta("hw_base_energy", 1.0)) * float(lp.get(kind, 0.0))
		l.light_color = Color(1.0, 0.63, 0.34) if lighting != "daylight" else Color(1.0, 0.84, 0.68)

	# --- Global illumination mode and solar sun override (no-ops for the default ambient + preset look).
	EnvironmentArt.apply_view_extras(env, sun, world_root, sky_mat, view, workspace, quality, house_result.get("bounds", AABB()), project)

	# --- Quality controls only touch rendering, never geometry or project data.
	viewport.msaa_3d = Viewport.MSAA_4X if capture_q else (Viewport.MSAA_2X if hi_q else Viewport.MSAA_DISABLED)
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	viewport.positional_shadow_atlas_size = 4096 if hi_q else 2048
	viewport.scaling_3d_scale = 1.0
	_apply_camera_optics(quality, effects, photo, photo_active, exposure_offset)

func _apply_camera_optics(quality: String, effects: Dictionary, photo: Dictionary, photo_active: bool, _unused: float = 0.0) -> void:
	var hi_q: bool = quality != "edit"
	if photo_active:
		camera.fov = float(photo.get("fov", 50.0))
	else:
		camera.fov = _rig.cam_fov
	var dof_on: bool = (bool(effects.get("dof", false)) or (photo_active and bool(photo.get("dof", false)))) and (hi_q or quality == "capture")
	cam_attr.dof_blur_far_enabled = dof_on
	cam_attr.dof_blur_far_distance = float(photo.get("focusDistance", 3.2))
	cam_attr.dof_blur_far_transition = maxf(0.8, float(photo.get("focusDistance", 3.2)) * 0.65)
	cam_attr.dof_blur_near_enabled = false
	cam_attr.dof_blur_amount = clampf(0.24 / maxf(1.4, float(photo.get("fStop", 2.8))), 0.015, 0.14) if dof_on else 0.05

# ---------------------------------------------------------------------------
# Callbacks used by the camera rig and capture pipeline
# ---------------------------------------------------------------------------

func photo_active() -> bool:
	## True while Photo Mode is on or a capture is being rendered.
	return bool(view.get("photoMode", false)) or _capture.capture_override

func active_photo() -> Dictionary:
	## The photo settings in force right now (capture override or live Photo Mode values).
	return _capture.capture_settings if _capture.capture_override else view.get("photo", {})

func photo_busy() -> bool:
	return _capture.busy

func pick_at(screen_pos: Vector2) -> void:
	_pick(screen_pos)

func cancel_reveal_silently() -> void:
	## Used when another camera move takes over mid-reveal: the sweep stops where it is.
	_section_cut.cancel()

func _refresh_capture_state() -> void:
	_apply_view_settings()
	_apply_layer_state()

func _on_photo_exported(result: Dictionary) -> void:
	photo_exported.emit(result)

# ---------------------------------------------------------------------------
# Camera: public API (the controllers live in camera_rig.gd)
# ---------------------------------------------------------------------------

func apply_camera_pose(pose: Dictionary, duration: float = 0.0, immediate: bool = false, mode: String = "orbit", bookmark_id: String = "") -> void:
	if pose.is_empty():
		return
	_rig.apply_pose(pose, duration, immediate, mode, bookmark_id)

func get_camera_pose() -> Dictionary:
	return _rig.get_camera_pose()

func set_input_enabled(enabled: bool) -> void:
	input_enabled = enabled
	if not enabled:
		_rig.dragging = 0

# ---------------------------------------------------------------------------
# Cutaway reveal (the sweep state lives in section_cut.gd)
# ---------------------------------------------------------------------------

func _update_reveal(delta: float) -> void:
	var done: bool = _section_cut.tick(delta)
	_apply_layer_state()
	if done:
		AppState.set_build({"section": {"enabled": true, "axis": "x", "position": _section_cut.to_pos, "pinned": true, "reveal": 1.0}})
		AppState.finish_reveal()
		cutaway_finished.emit()

func start_cutaway_reveal(duration: float = 5.0, from_pos: float = 9.5, to_pos: float = -1.2) -> void:
	_section_cut.start(duration, from_pos, to_pos, bool(view.get("reducedMotion", false)))
	_rig.transition = {}
	_rig.dragging = 0
	# Commit the camera pose exactly where it is and keep it fixed for the shot.
	_rig.freeze_for_reveal()
	_apply_layer_state()
	if _section_cut.t >= _section_cut.dur:
		_update_reveal(0.0)

func stop_cutaway_reveal() -> void:
	if not _section_cut.active:
		return
	_section_cut.cancel()
	AppState.set_build({"section": {"enabled": true, "axis": "x", "position": _section_cut.pos, "pinned": true, "reveal": smoothstep(0.36, 0.8, _section_cut.progress())}})
	AppState.finish_reveal()
	_apply_layer_state()

func is_reveal_playing() -> bool:
	return _section_cut.active

# ---------------------------------------------------------------------------
# Frame update: preview throttle, transitions, reveal, walking, stats
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	_frame_measure()
	if _pending_preview and Time.get_ticks_msec() - _last_preview_ms >= 90:
		_last_preview_ms = Time.get_ticks_msec()
		_pending_preview = false
		if preview_project.is_empty():
			if _preview_active:
				_preview_active = false
				_rebuild_house(project, false)
				_apply_view_settings()
		else:
			if not _preview_active:
				_preview_active = true
			_rebuild_house(preview_project, true)
			_apply_view_settings()
	# A running capture owns the camera: the rig must not move it while faces are rendered.
	if not _capture.busy:
		if not _rig.transition.is_empty():
			_rig.update_transition(delta)
		elif _section_cut.active:
			_update_reveal(delta)
		elif _rig.mode == "walk":
			_rig.update_walk(delta)

# ---------------------------------------------------------------------------
# Input: orbit, walk look, pan, zoom and picking
# ---------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	_rig.handle_input(event)

func _ray_aabb(origin: Vector3, dir: Vector3, box: AABB) -> float:
	var tmin := -INF
	var tmax := INF
	for axis in 3:
		var o: float = origin[axis]
		var d: float = dir[axis]
		var bmin: float = box.position[axis]
		var bmax: float = box.end[axis]
		if absf(d) < 0.0000001:
			if o < bmin or o > bmax:
				return -1.0
		else:
			var t1: float = (bmin - o) / d
			var t2: float = (bmax - o) / d
			if t1 > t2:
				var tmp := t1
				t1 = t2
				t2 = tmp
			tmin = maxf(tmin, t1)
			tmax = minf(tmax, t2)
			if tmin > tmax:
				return -1.0
	if tmax < 0.0:
		return -1.0
	return tmin if tmin > 0.0 else tmax

func _mesh_pick_box(m: Node) -> AABB:
	## Local-space AABB of a pickable mesh. Works for single meshes and MultiMesh batches.
	if m is MeshInstance3D:
		var mi := m as MeshInstance3D
		if mi.mesh != null:
			return mi.mesh.get_aabb().grow(0.01)
	elif m is MultiMeshInstance3D:
		var mmi := m as MultiMeshInstance3D
		if mmi.multimesh != null:
			return mmi.multimesh.get_aabb().grow(0.01)
	return AABB()

func _pick(screen_pos: Vector2) -> void:
	if camera == null:
		return
	var origin := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	if dir.length() < 0.0001:
		return
	dir = dir.normalized()
	var best_t := INF
	var best_mesh: Node3D = null
	var pickable_only: bool = workspace != "build"
	for m in house_meshes:
		if not is_instance_valid(m) or not m.visible:
			continue
		if pickable_only and not bool(m.get_meta("hw_pickable", false)):
			continue
		var gi := m as Node3D
		if gi == null:
			continue
		var box: AABB = _mesh_pick_box(m)
		if box.size == Vector3.ZERO:
			continue
		var inv: Transform3D = gi.global_transform.affine_inverse()
		var lo: Vector3 = inv * origin
		var ld: Vector3 = inv.basis * dir
		var t: float = _ray_aabb(lo, ld, box)
		if t > 0.0 and t < best_t:
			best_t = t
			best_mesh = gi
	if best_mesh == null:
		if workspace != "build":
			AppState.clear_selection()
		return
	var layer := str(best_mesh.get_meta("hw_layer", ""))
	if workspace == "build":
		AppState.set_ui({"layerNote": layer})
		if bool(best_mesh.get_meta("hw_pickable", false)):
			var k := str(best_mesh.get_meta("hw_kind", ""))
			var i := str(best_mesh.get_meta("hw_id", ""))
			if i != "":
				AppState.set_selection(k, i)
		return
	var kind := str(best_mesh.get_meta("hw_kind", ""))
	var id := str(best_mesh.get_meta("hw_id", ""))
	if id != "":
		AppState.set_selection(kind, id)
		object_picked.emit(kind, id)

# ---------------------------------------------------------------------------
# Performance measurement
# ---------------------------------------------------------------------------

func _frame_measure() -> void:
	var now := Time.get_ticks_usec()
	if _frame_last_usec > 0:
		var ms: float = float(now - _frame_last_usec) / 1000.0
		_frame_times.append(ms)
		if _frame_times.size() > 360:
			_frame_times.pop_front()
		_stats["frames"] = int(_stats.get("frames", 0)) + 1
	_frame_last_usec = now

func reset_perf() -> void:
	_frame_times.clear()
	_frame_last_usec = 0
	_stats["frames"] = 0

func _pct(sorted_arr: Array, p: float) -> float:
	if sorted_arr.is_empty():
		return 0.0
	var idx: int = clampi(int(round((float(sorted_arr.size()) - 1.0) * p)), 0, sorted_arr.size() - 1)
	return float(sorted_arr[idx])

func get_render_info() -> Dictionary:
	var arr := _frame_times.duplicate()
	arr.sort()
	var n := arr.size()
	var avg := 0.0
	for v in arr:
		avg += float(v)
	if n > 0:
		avg /= float(n)
	var vram_bytes: int = int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED))
	var adapter := RenderingServer.get_video_adapter_name()
	var api := RenderingServer.get_video_adapter_api_version()
	var driver := RenderingServer.get_current_rendering_driver_name().capitalize()
	var method := RenderingServer.get_current_rendering_method()
	var draw_calls := int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	var prims := int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
	return {
		"adapter": adapter,
		"vendor": RenderingServer.get_video_adapter_vendor(),
		"api": api,
		"method": method,
		"driver": driver,
		"renderer": "%s %s · %s" % [driver, method, adapter],
		"vram_mb": snappedf(float(vram_bytes) / 1048576.0, 0.1),
		"draw_calls": draw_calls,
		"primitives": prims,
		"frames": n,
		"samples_total": int(_stats.get("frames", 0)),
		"fps": (1000.0 / avg) if avg > 0.0 else 0.0,
		"frame_ms_avg": avg,
		"frame_ms_p50": _pct(arr, 0.5),
		"frame_ms_p95": _pct(arr, 0.95),
		"frame_ms_p99": _pct(arr, 0.99),
		"max_ms": float(arr[n - 1]) if n > 0 else 0.0,
		"viewport": [int(viewport.size.x), int(viewport.size.y)],
		"quality": "capture" if _capture_override else str(view.get("quality", "showcase")),
		"lighting": str(view.get("lighting", "golden")),
		"msaa": "4x" if viewport.msaa_3d == Viewport.MSAA_4X else ("2x" if viewport.msaa_3d == Viewport.MSAA_2X else "off"),
		"mesh_count": house_meshes.size() + env_meshes.size(),
		"tree_count": int(env_result.get("tree_count", 0)),
		"missing_parts": missing_parts.duplicate(),
		"rebuilt": house_result.get("rebuilt", []),
	}

# ---------------------------------------------------------------------------
# Photo capture: public API (the pipeline lives in capture_pipeline.gd)
# ---------------------------------------------------------------------------

static func _png_dimensions(abs_path: String) -> Dictionary:
	return CaptureScript.png_dimensions(abs_path)

func capture_photo(width: int, height: int, photo: Dictionary) -> Dictionary:
	return await _capture.capture_photo(width, height, photo)

func capture_panorama(photo: Dictionary = {}) -> Dictionary:
	## 360° equirectangular PNG from the current camera position and orientation. Default size
	## 4096 × 2048 (override with photo["panoramaWidth"]). Returns
	## {ok, error, width, height, path, abs_path, verified, mode: "equirectangular", ms}.
	return await _capture.capture_panorama(self, photo)
