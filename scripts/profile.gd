extends SceneTree
## Housewright render benchmark. Runs the real HWSceneView with the demo project over a
## fixed six-pose camera sequence at an exact render size and graphics preset.
##
## Usage:
##   godot --path . --resolution 640x400 -s res://scripts/profile.gd -- \
##       --width=1920 --height=1080 --preset=showcase --out=/abs/path/perf.json
## Options: --preset=edit|showcase|capture, --lighting=golden|daylight|night,
##          --hold=1.8 (seconds measured per pose), --settle=0.9, --out=<path>
## Vsync is disabled for this process so frame times are not capped to the display refresh.
## The SubViewport renders at width x height even when that is larger than the desktop, so
## 2560x1440 and 3840x2160 can be measured on a 1080p display; the actual viewport size is
## read back from the renderer and recorded in the report.

const POSES := [
	{"id": "approach", "ws": "walkthrough", "bookmark": "cam-approach"},
	{"id": "kitchen", "ws": "walkthrough", "bookmark": "cam-kitchen"},
	{"id": "living", "ws": "walkthrough", "bookmark": "cam-living"},
	{"id": "deck", "ws": "walkthrough", "bookmark": "cam-deck"},
	{"id": "cutaway", "ws": "build", "bookmark": "cam-cutaway", "section": true},
	{"id": "build_overview_framing", "ws": "build", "bookmark": "cam-build", "section": false, "stage": 2.0, "isolate": "framing"},
]
const ALL_LAYERS := {"site": "show", "foundation": "show", "framing": "show", "services": "show", "envelope": "show", "finishes": "show", "furnishings": "show"}

var _width := 1920
var _height := 1080
var _preset := "showcase"
var _lighting := "golden"
var _hold := 1.8
var _settle := 0.9
var _out_path := ""

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var s := str(a)
		if s.begins_with("--width="):
			_width = int(s.substr(8))
		elif s.begins_with("--height="):
			_height = int(s.substr(9))
		elif s.begins_with("--preset="):
			_preset = s.substr(9)
		elif s.begins_with("--lighting="):
			_lighting = s.substr(11)
		elif s.begins_with("--hold="):
			_hold = float(s.substr(7))
		elif s.begins_with("--settle="):
			_settle = float(s.substr(9))
		elif s.begins_with("--out="):
			_out_path = s.substr(6)
	_run.call_deferred()

func _wait(sec: float) -> void:
	await create_timer(sec).timeout

func _pct(sorted_arr: Array, p: float) -> float:
	if sorted_arr.is_empty():
		return 0.0
	var idx: int = clampi(int(round((float(sorted_arr.size()) - 1.0) * p)), 0, sorted_arr.size() - 1)
	return float(sorted_arr[idx])

func _fail(msg: String) -> void:
	printerr("PROFILE_ERROR: ", msg)
	var res := {"ok": false, "error": msg, "width": _width, "height": _height, "preset": _preset}
	_write_result(res, true)
	quit(1)

func _write_result(res: Dictionary, force: bool = false) -> void:
	var text := JSON.stringify(res, "  ")
	if _out_path != "" and (force or true):
		var abs_path := _out_path
		DirAccess.make_dir_recursive_absolute(abs_path.get_base_dir())
		var f := FileAccess.open(abs_path, FileAccess.WRITE)
		if f != null:
			f.store_string(text + "\n")
			f.close()
	if force:
		print(text)
	else:
		print("PROFILE_JSON_BEGIN")
		print(text)
		print("PROFILE_JSON_END")

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		_fail("The benchmark needs a rendering display; do not pass --headless.")
		return
	if not ["edit", "showcase", "capture"].has(_preset):
		_fail("--preset must be edit, showcase or capture")
		return
	if _width < 640 or _height < 360:
		_fail("--width and --height must be at least 640x360")
		return
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var st = root.get_node("AppState")
	st.reset_to_demo(false)
	# Loaded at runtime: a -s script compiles before the AppState autoload identifier is available.
	var scene_view_script = load("res://src/scene/scene_view.gd")
	if scene_view_script == null:
		_fail("Could not load the scene view script.")
		return
	var sv = scene_view_script.new()
	root.add_child(sv)
	# Keep the SceneView control at the target size even if the desktop window is smaller,
	# and render its SubViewport at exactly width x height.
	sv.anchor_left = 0.0
	sv.anchor_top = 0.0
	sv.anchor_right = 0.0
	sv.anchor_bottom = 0.0
	sv.position = Vector2.ZERO
	sv.size = Vector2(_width, _height)
	sv.container.stretch = false
	sv.viewport.size = Vector2i(_width, _height)
	st.set_view({"quality": _preset, "lighting": _lighting, "reducedMotion": false, "photoMode": false, "effects": {"shadows": true, "ao": true, "bloom": true, "fog": true, "dof": false, "lightShafts": true, "reflections": true}})
	await _wait(1.0)
	var info0: Dictionary = sv.get_render_info()
	var vp0: Array = info0.get("viewport", [0, 0])
	if int(vp0[0]) != _width or int(vp0[1]) != _height:
		_fail("SubViewport is %sx%s, expected %dx%d" % [str(vp0[0]), str(vp0[1]), _width, _height])
		return
	if st.missing_assets().size() > 0:
		_fail("Demo project reports missing assets: %s" % str(st.missing_assets()))
		return

	var all_frames: Array = []
	var pose_reports: Array = []
	var samples := 0
	for pose in POSES:
		var ws := str(pose["ws"])
		if st.workspace != ws:
			st.set_workspace(ws)
		if ws == "build":
			var stage := float(pose.get("stage", 5.0))
			var iso := str(pose.get("isolate", ""))
			var section := {"enabled": bool(pose.get("section", false)), "axis": "x", "position": (-1.2 if bool(pose.get("section", false)) else 9.5), "pinned": bool(pose.get("section", false)), "reveal": 1.0}
			st.set_build({"stageIndex": stage, "playing": false, "mode": "tour", "isolated": iso, "roofOff": false, "layers": ALL_LAYERS, "section": section})
		else:
			st.set_build({"stageIndex": 5.0, "playing": false, "mode": "tour", "isolated": "", "roofOff": false, "layers": ALL_LAYERS, "section": {"enabled": false, "axis": "x", "position": 9.5, "pinned": false, "reveal": 1.0}})
		var pose_opts := {"immediate": true, "duration": 0.0, "lighting": false}
		if _lighting == "golden":
			pose_opts["lighting"] = (ws == "build" and bool(pose.get("section", false))) or ws == "walkthrough"
		st.focus_bookmark(str(pose["bookmark"]), pose_opts)
		await _wait(_settle)
		sv.reset_perf()
		await _wait(_hold)
		var frames: Array = sv._frame_times.duplicate()
		var info: Dictionary = sv.get_render_info()
		for f in frames:
			all_frames.append(float(f))
		samples += 1
		pose_reports.append({
			"pose": str(pose["id"]),
			"workspace": ws,
			"frames": frames.size(),
			"fps_avg": snappedf(float(info.get("fps", 0.0)), 0.01),
			"frame_ms_avg": snappedf(float(info.get("frame_ms_avg", 0.0)), 0.001),
			"frame_ms_p50": snappedf(float(info.get("frame_ms_p50", 0.0)), 0.001),
			"frame_ms_p95": snappedf(float(info.get("frame_ms_p95", 0.0)), 0.001),
			"frame_ms_p99": snappedf(float(info.get("frame_ms_p99", 0.0)), 0.001),
			"draw_calls": int(info.get("draw_calls", 0)),
			"primitives": int(info.get("primitives", 0)),
		})
	all_frames.sort()
	var n := all_frames.size()
	if n < 30:
		_fail("Only %d frames were measured; the renderer is not producing frames." % n)
		return
	var sum := 0.0
	for f in all_frames:
		sum += float(f)
	var avg := sum / float(n)
	var p50 := _pct(all_frames, 0.5)
	var p95 := _pct(all_frames, 0.95)
	var p99 := _pct(all_frames, 0.99)
	var info_end: Dictionary = sv.get_render_info()
	var win_size := DisplayServer.window_get_size()
	var screen_size := DisplayServer.screen_get_size()
	var gv: Dictionary = Engine.get_version_info()
	var res := {
		"ok": true,
		"app": "Housewright",
		"app_version": "0.1.0",
		"timestamp": Time.get_datetime_string_from_system(),
		"unix_time": int(Time.get_unix_time_from_system()),
		"preset": _preset,
		"lighting": _lighting,
		"requested_render_size": [_width, _height],
		"viewport": info_end.get("viewport", []),
		"rendered_offscreen_larger_than_window": bool(_width > win_size.x or _height > win_size.y),
		"window_size": [win_size.x, win_size.y],
		"desktop_size": [screen_size.x, screen_size.y],
		"vsync": "disabled for this process",
		"frames_measured": n,
		"poses": samples,
		"hold_seconds_per_pose": _hold,
		"settle_seconds_per_pose": _settle,
		"fps_avg": snappedf(1000.0 / avg, 0.01),
		"frame_ms_avg": snappedf(avg, 0.001),
		"frame_ms_p50": snappedf(p50, 0.001),
		"frame_ms_p95": snappedf(p95, 0.001),
		"frame_ms_p99": snappedf(p99, 0.001),
		"frame_ms_max": snappedf(float(all_frames[n - 1]), 0.001),
		"draw_calls_last_pose": int(info_end.get("draw_calls", 0)),
		"primitives_last_pose": int(info_end.get("primitives", 0)),
		"mesh_count": int(info_end.get("mesh_count", 0)),
		"tree_count": int(info_end.get("tree_count", 0)),
		"missing_parts": info_end.get("missing_parts", []),
		"vram_mb": float(info_end.get("vram_mb", 0.0)),
		"renderer": str(info_end.get("renderer", "")),
		"adapter": str(info_end.get("adapter", "")),
		"vendor": str(info_end.get("vendor", "")),
		"driver": str(info_end.get("driver", "")),
		"method": str(info_end.get("method", "")),
		"graphics_api": RenderingServer.get_video_adapter_api_version(),
		"msaa": str(info_end.get("msaa", "")),
		"godot_version": str(gv.get("string", "")),
		"os": "%s %s" % [OS.get_name(), OS.get_version()],
		"cpu": OS.get_processor_name(),
		"cpu_threads": OS.get_processor_count(),
		"memory_mb": int(float(OS.get_memory_info().get("physical", 0)) / 1048576.0),
		"pose_reports": pose_reports,
		"notes": "Fixed six-pose sequence (approach, kitchen, living, deck, cutaway, framing overview) with instant cuts, per-pose settle then measurement. Vsync disabled; timers are wall-clock frame deltas of the live Forward+ renderer. Values vary run to run.",
	}
	_write_result(res)
	quit(0)
