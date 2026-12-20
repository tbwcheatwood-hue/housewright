extends SceneTree
## Captures the shipped documentation screenshots from the real app UI in fullscreen.
## Run: DISPLAY=:0 godot --path . --fullscreen -s res://scripts/capture_shots.gd -- --skip-tour
## The window must be 1920x1080 for the screenshots (the UI shots are root-viewport grabs).

const OUT_DEFAULT := "res://docs/screenshots/"

var out_dir := ""
var main: Control
var st: Node

func _initialize() -> void:
	_run.call_deferred()

func _parse_out() -> String:
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--out="):
			var p := str(a).substr(6)
			if p.begins_with("res://") or p.begins_with("user://"):
				return ProjectSettings.globalize_path(p)
			return p
	return ProjectSettings.globalize_path(OUT_DEFAULT)

func _wait(sec: float) -> void:
	await create_timer(sec).timeout

func _shot(name: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	var path := out_dir.path_join(name + ".png")
	var err := img.save_png(path)
	print("SHOT %s %dx%d err=%d" % [name, img.get_width(), img.get_height(), err])

func _pv_event(pv: Control, local: Vector2, motion: bool, pressed: bool, rel: Vector2 = Vector2.ZERO) -> void:
	if motion:
		var mm := InputEventMouseMotion.new()
		mm.position = local
		mm.global_position = pv.global_position + local
		mm.relative = rel
		mm.button_mask = MOUSE_BUTTON_MASK_LEFT
		pv._gui_input(mm)
	else:
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_LEFT
		mb.pressed = pressed
		mb.position = local
		mb.global_position = pv.global_position + local
		mb.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		pv._gui_input(mb)
	await process_frame

func _run() -> void:
	out_dir = _parse_out()
	DirAccess.make_dir_recursive_absolute(out_dir)
	main = load("res://src/ui/main.tscn").instantiate()
	root.add_child(main)
	st = root.get_node("AppState")
	await _wait(3.5)
	var win_size: Vector2i = root.size
	print("SCREENSHOT_WINDOW ", win_size.x, "x", win_size.y, " out=", out_dir)
	if win_size != Vector2i(1920, 1080):
		print("WARNING: run in fullscreen on a 1920x1080 display for 1920x1080 screenshots.")
	await _shot("01-plan")

	# --- Plan: mid-drag invalid wall move shows the amber preview and the explanation.
	var pv: Control = main.plan_ws._plan_view
	var a: Vector2 = pv.world_to_screen(Vector2(-3.0, -0.75))
	var b: Vector2 = pv.world_to_screen(Vector2(-3.0, -2.35))
	await _pv_event(pv, a, false, true)
	var prev := a
	for i in range(1, 7):
		var c := a.lerp(b, float(i) / 6.0)
		await _pv_event(pv, c, true, false, c - prev)
		prev = c
	await _wait(0.5)
	await _shot("02-plan-edit-validation")
	await _pv_event(pv, b, false, false)
	await _wait(0.6)
	# Clear the rejection toast so it does not bleed into the walkthrough screenshots.
	st.dismiss_toast()
	main._toast_root.visible = false
	await _wait(0.3)

	# --- Walkthrough states.
	st.set_workspace("walkthrough")
	await _wait(3.0)
	await _shot("03-walkthrough-approach")
	main.walk_panel._bookmark_btns["cam-kitchen"].emit_signal("pressed")
	await _wait(2.8)
	await _shot("04-walkthrough-kitchen")
	main.walk_panel._bookmark_btns["cam-deck"].emit_signal("pressed")
	await _wait(2.2)
	main.walk_panel._light_btns["night"].emit_signal("pressed")
	await _wait(1.6)
	await _shot("05-walkthrough-night-deck")
	main.walk_panel._light_btns["golden"].emit_signal("pressed")
	await _wait(0.8)
	st.set_photo_mode(true)
	await _wait(1.4)
	await _shot("06-walkthrough-photo-mode")

	# --- Clean photo exports through the real capture path (no interface in the PNG).
	var sv: Control = main.scene_view
	var photo_deck: Dictionary = st.view.get("photo", {}).duplicate(true)
	photo_deck["fov"] = 50.0
	photo_deck["exposure"] = 0.0
	photo_deck["dof"] = false
	photo_deck["savePath"] = out_dir.path_join("10-photo-deck-golden-1920x1080.png")
	var r1: Dictionary = await sv.capture_photo(1920, 1080, photo_deck)
	print("PHOTO_DECK ok=", r1.get("ok", false), " verified=", r1.get("verified", false), " ", r1.get("width", 0), "x", r1.get("height", 0), " renderer=", r1.get("renderer", ""), " err=", r1.get("error", ""))
	st.set_photo_mode(false)
	await _wait(0.5)

	# --- Kitchen clean photo with depth of field enabled.
	main.walk_panel._bookmark_btns["cam-kitchen"].emit_signal("pressed")
	await _wait(2.6)
	st.set_photo_mode(true)
	await _wait(0.6)
	st.set_photo_effect("fov", 58.0)
	st.set_photo_effect("exposure", 0.1)
	st.set_photo_effect("dof", true)
	st.set_photo_effect("focusDistance", 3.0)
	st.set_photo_effect("fStop", 2.4)
	await _wait(0.6)
	var photo_kitchen: Dictionary = st.view.get("photo", {}).duplicate(true)
	photo_kitchen["savePath"] = out_dir.path_join("11-photo-kitchen-golden-1920x1080.png")
	var r2: Dictionary = await sv.capture_photo(1920, 1080, photo_kitchen)
	print("PHOTO_KITCHEN ok=", r2.get("ok", false), " verified=", r2.get("verified", false), " ", r2.get("width", 0), "x", r2.get("height", 0), " err=", r2.get("error", ""))
	st.set_photo_mode(false)
	st.set_photo_effect("dof", false)
	st.set_photo_effect("fov", 50.0)
	st.set_photo_effect("exposure", 0.0)
	st.set_photo_effect("focusDistance", 3.2)
	st.set_photo_effect("fStop", 2.8)
	await _wait(0.5)

	# --- Build View states.
	st.set_workspace("build")
	await _wait(2.8)
	await _shot("07-build-complete")
	main.build_panel._on_chip(2)
	await _wait(0.4)
	st.set_section_patch({"enabled": true, "axis": "x", "position": 0.35, "pinned": false, "reveal": 1.0})
	await _wait(1.4)
	await _shot("08-build-framing-section")
	main._on_reveal_requested()
	await _wait(3.0)
	await _shot("09-build-cutaway-reveal")
	await _wait(4.2)

	# --- First-run tour card over the plan.
	main._on_replay_tour()
	await _wait(1.6)
	await _shot("12-first-run-tour")
	print("SCREENSHOTS_DONE")
	quit()
