extends RefCounted
class_name HWCameraRig
## Camera controllers for HWSceneView: orbit, first-person walkthrough with collision and photo
## framing, plus scripted transitions between bookmarks and reveal freezes.
##
## The rig owns all camera state and writes it to a Camera3D. It reads live scene state from the
## owning view (view settings, collision world, workspace, input and photo flags) and calls back
## for picking, reveal state and camera-moved notifications, so the view stays a thin coordinator.

const Schema = preload("res://src/core/schema.gd")
const Collision = preload("res://src/walkthrough/collision.gd")

var owner_view = null
var camera: Camera3D = null

# Orbit state.
var orbit_pos: Vector3 = Vector3(-15.5, 14.2, 16.5)
var orbit_target: Vector3 = Vector3(-0.5, 1.2, 0.6)
var orbit_fov: float = 32.0
# First-person state.
var walk_pos: Vector3 = Vector3(-5.55, 1.92, 1.15)
var yaw: float = 0.0
var pitch: float = 0.0
var cam_fov: float = 32.0
var mode: String = "orbit"
# Scripted transition between two poses.
var transition: Dictionary = {}
# Mouse interaction state.
var dragging: int = 0
var drag_moved: bool = false
var last_mouse: Vector2 = Vector2.ZERO
var ignore_mode_signal: bool = false
var last_emitted_cam_ms: int = 0

func setup(cam: Camera3D, view_owner) -> void:
	camera = cam
	owner_view = view_owner

func _view() -> Dictionary:
	if owner_view == null:
		return {}
	return owner_view.view

func _reduced_motion() -> bool:
	return bool(_view().get("reducedMotion", false))

func _photo_on() -> bool:
	if owner_view == null:
		return false
	return bool(owner_view.photo_active())

func _photo_dict() -> Dictionary:
	if owner_view == null:
		return {}
	return owner_view.active_photo()

func sync_walk_from_camera() -> void:
	walk_pos = camera.global_position
	var fwd: Vector3 = -camera.global_transform.basis.z
	yaw = atan2(-fwd.x, -fwd.z)
	pitch = asin(clampf(fwd.y, -0.999, 0.999))

func sync_orbit_from_camera() -> void:
	orbit_pos = camera.global_position
	orbit_target = orbit_pos - camera.global_transform.basis.z * 4.0
	orbit_fov = camera.fov
	cam_fov = camera.fov

func apply_camera_transform() -> void:
	if camera == null:
		return
	if mode == "walk" and transition.is_empty():
		camera.global_position = walk_pos
		camera.rotation = Vector3(pitch, yaw, 0.0)
	else:
		camera.global_position = orbit_pos
		if orbit_pos.distance_to(orbit_target) > 0.01:
			camera.look_at(orbit_target, Vector3.UP)
	var photo: Dictionary = _photo_dict()
	camera.fov = float(photo.get("fov", 50.0)) if _photo_on() else cam_fov

func on_view_changed(new_mode: String) -> void:
	if new_mode != mode and not ignore_mode_signal and transition.is_empty():
		if new_mode == "walk":
			sync_walk_from_camera()
		else:
			sync_orbit_from_camera()
		mode = new_mode

func apply_pose(pose: Dictionary, duration: float = 0.0, immediate: bool = false, pose_mode: String = "orbit", bookmark_id: String = "") -> void:
	if pose.is_empty() or camera == null:
		return
	var pos_arr: Array = pose.get("position", [0.0, 2.0, 8.0])
	var tgt_arr: Array = pose.get("target", [0.0, 1.5, 0.0])
	var to_pos := Vector3(float(pos_arr[0]), float(pos_arr[1]), float(pos_arr[2]))
	var to_target := Vector3(float(tgt_arr[0]), float(tgt_arr[1]), float(tgt_arr[2]))
	var to_fov: float = float(pose.get("fov", 50.0))
	var target_mode: String = pose_mode if pose_mode in ["orbit", "walk"] else "orbit"
	if bool(owner_view.is_reveal_playing()):
		owner_view.cancel_reveal_silently()
	if _reduced_motion():
		duration = 0.0
	if not bookmark_id.is_empty():
		orbit_target = to_target
	if duration <= 0.02 or immediate:
		transition = {}
		ignore_mode_signal = true
		mode = target_mode
		if mode == "orbit" and AppState.view.get("cameraMode", "") != "orbit":
			AppState.set_view({"cameraMode": "orbit"})
		elif mode == "walk" and AppState.view.get("cameraMode", "") != "walk":
			AppState.set_view({"cameraMode": "walk"})
		ignore_mode_signal = false
		orbit_pos = to_pos
		orbit_target = to_target
		cam_fov = to_fov
		walk_pos = to_pos
		var dir: Vector3 = to_target - to_pos
		if dir.length() > 0.001:
			yaw = atan2(-dir.x, -dir.z)
			pitch = asin(clampf(dir.normalized().y, -0.999, 0.999))
		apply_camera_transform()
		emit_camera_moved()
		return
	# Smooth scripted transition from wherever the camera is right now.
	transition = {
		"t": 0.0, "dur": maxf(0.05, duration),
		"from_pos": camera.global_position, "from_target": camera.global_position - camera.global_transform.basis.z * 4.0, "from_fov": camera.fov,
		"to_pos": to_pos, "to_target": to_target, "to_fov": to_fov, "mode": target_mode,
	}
	ignore_mode_signal = true
	if AppState.view.get("cameraMode", "") != target_mode:
		AppState.set_view({"cameraMode": target_mode})
	ignore_mode_signal = false
	mode = target_mode
	dragging = 0

func update_transition(delta: float) -> void:
	if transition.is_empty() or camera == null:
		return
	transition["t"] = float(transition["t"]) + delta
	var p: float = clampf(float(transition["t"]) / float(transition["dur"]), 0.0, 1.0)
	var e: float = p * p * p * (p * (p * 6.0 - 15.0) + 10.0) if not _reduced_motion() else p
	var pos: Vector3 = (transition["from_pos"] as Vector3).lerp(transition["to_pos"] as Vector3, e)
	var tgt: Vector3 = (transition["from_target"] as Vector3).lerp(transition["to_target"] as Vector3, e)
	var fov: float = lerpf(float(transition["from_fov"]), float(transition["to_fov"]), e)
	camera.global_position = pos
	if pos.distance_to(tgt) > 0.01:
		camera.look_at(tgt, Vector3.UP)
	camera.fov = fov if not _photo_on() else camera.fov
	if p >= 1.0:
		var end_mode: String = str(transition.get("mode", "orbit"))
		var end_pos: Vector3 = transition.get("to_pos", pos)
		var end_tgt: Vector3 = transition.get("to_target", tgt)
		var end_fov: float = float(transition.get("to_fov", fov))
		transition = {}
		mode = end_mode
		orbit_pos = end_pos
		orbit_target = end_tgt
		orbit_fov = end_fov
		cam_fov = end_fov
		walk_pos = end_pos
		var dir: Vector3 = end_tgt - end_pos
		if dir.length() > 0.001:
			yaw = atan2(-dir.x, -dir.z)
			pitch = asin(clampf(dir.normalized().y, -0.999, 0.999))
		apply_camera_transform()
		emit_camera_moved()

func emit_camera_moved() -> void:
	if owner_view == null:
		return
	var now := Time.get_ticks_msec()
	if now - last_emitted_cam_ms < 80:
		return
	last_emitted_cam_ms = now
	owner_view.camera_moved.emit(get_camera_pose())

func get_camera_pose() -> Dictionary:
	var pos: Vector3 = camera.global_position
	var fwd: Vector3 = -camera.global_transform.basis.z
	var tgt: Vector3 = pos + fwd * 4.0
	return {"position": Schema.arr3(pos), "target": Schema.arr3(tgt), "fov": camera.fov, "mode": mode}

func freeze_for_reveal() -> void:
	# Commit the camera pose exactly where it is and keep it fixed for the shot.
	mode = "orbit"
	orbit_pos = camera.global_position
	orbit_target = orbit_pos - camera.global_transform.basis.z * 4.0
	cam_fov = camera.fov

func update_walk(delta: float) -> void:
	if owner_view == null or camera == null:
		return
	if not bool(owner_view.input_enabled) or bool(owner_view.photo_busy()) or bool(_view().get("photoMode", false)):
		return
	if str(owner_view.workspace) == "plan" or (owner_view.collision_world as Dictionary).is_empty():
		return
	var fwd_in := (1.0 if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP) else 0.0) - (1.0 if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN) else 0.0)
	var strafe_in := (1.0 if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT) else 0.0) - (1.0 if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT) else 0.0)
	if absf(fwd_in) < 0.01 and absf(strafe_in) < 0.01:
		return
	var speed: float = 1.6 * float(_view().get("moveSpeed", 1.0))
	if Input.is_key_pressed(KEY_SHIFT):
		speed *= 1.7
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	var wish := fwd * fwd_in + right * strafe_in
	if wish.length() > 0.001:
		wish = wish.normalized() * speed * delta
	var cur := Vector2(walk_pos.x, walk_pos.z)
	var cworld: Dictionary = owner_view.collision_world
	# Foot height selects the walkable level/stair ramp nearest to the walker (multi-level).
	var foot_y: float = walk_pos.y - Schema.EYE_HEIGHT
	var nxt: Vector2 = Collision.resolve_move(cworld, cur, Vector2(wish.x, wish.z), 0.24, foot_y)
	var floor_y: float = Collision.floor_height_at(cworld, nxt, foot_y)
	var target_y: float = floor_y + Schema.EYE_HEIGHT
	var new_y: float = lerpf(walk_pos.y, target_y, 1.0 - exp(-9.0 * delta))
	walk_pos = Vector3(nxt.x, new_y, nxt.y)
	apply_camera_transform()
	emit_camera_moved()

func cancel_transition_for_input() -> void:
	if transition.is_empty():
		return
	var end_mode: String = str(transition.get("mode", "orbit"))
	transition = {}
	mode = end_mode
	if end_mode == "walk":
		sync_walk_from_camera()
		cam_fov = camera.fov
	else:
		sync_orbit_from_camera()

func handle_input(event: InputEvent) -> void:
	if owner_view == null or camera == null:
		return
	if not bool(owner_view.input_enabled) or bool(owner_view.photo_busy()):
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			if mode == "orbit" and transition.is_empty() and not bool(owner_view.is_reveal_playing()):
				var off: Vector3 = orbit_pos - orbit_target
				var dist: float = clampf(off.length() * 0.89, 0.6, 46.0)
				orbit_pos = orbit_target + off.normalized() * dist
				apply_camera_transform()
				emit_camera_moved()
			owner_view.accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			if mode == "orbit" and transition.is_empty() and not bool(owner_view.is_reveal_playing()):
				var off2: Vector3 = orbit_pos - orbit_target
				var dist2: float = clampf(off2.length() * 1.12, 0.6, 46.0)
				orbit_pos = orbit_target + off2.normalized() * dist2
				apply_camera_transform()
				emit_camera_moved()
			owner_view.accept_event()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				if bool(owner_view.is_reveal_playing()):
					owner_view.accept_event()
					return
				if not transition.is_empty():
					cancel_transition_for_input()
				dragging = 1
				drag_moved = false
				last_mouse = mb.position
			else:
				if dragging == 1 and not drag_moved:
					owner_view.pick_at(mb.position)
				dragging = 0
			owner_view.accept_event()
		elif mb.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			if mb.pressed:
				if not transition.is_empty():
					cancel_transition_for_input()
				dragging = 2
				drag_moved = false
				last_mouse = mb.position
			else:
				dragging = 0
			owner_view.accept_event()
	elif event is InputEventMouseMotion and dragging > 0:
		var mm: InputEventMouseMotion = event
		var rel: Vector2 = mm.relative
		if rel.length() > 1.5:
			drag_moved = true
		if mode == "walk" and dragging == 1:
			yaw -= rel.x * 0.0042
			pitch = clampf(pitch - rel.y * 0.0034, -1.25, 1.25)
			apply_camera_transform()
			emit_camera_moved()
		elif dragging == 1:
			var off: Vector3 = orbit_pos - orbit_target
			var dist: float = maxf(0.4, off.length())
			# Yaw around world up, then pitch around the camera's right axis.
			var yaw_delta := -rel.x * 0.0052
			off = off.rotated(Vector3.UP, yaw_delta)
			var right: Vector3 = off.cross(Vector3.UP).normalized()
			if right.length() > 0.01:
				var pitch_delta := clampf(-rel.y * 0.0042, -1.2, 1.2)
				var cand: Vector3 = off.rotated(right, pitch_delta)
				if cand.y > 0.12 and cand.y < dist * 0.98:
					off = cand
			orbit_pos = orbit_target + off.normalized() * dist
			apply_camera_transform()
			emit_camera_moved()
		elif dragging == 2:
			var basis: Basis = camera.global_transform.basis
			var right_v: Vector3 = basis.x
			var up_v: Vector3 = basis.y
			var factor: float = maxf(1.5, orbit_pos.distance_to(orbit_target)) * 0.0015
			var pan: Vector3 = (-right_v * rel.x + up_v * rel.y) * factor
			if mode == "walk":
				walk_pos += pan
				walk_pos.y = clampf(walk_pos.y, 0.7, 6.0)
			else:
				orbit_target += pan
				orbit_pos += pan
			apply_camera_transform()
			emit_camera_moved()
		owner_view.accept_event()
