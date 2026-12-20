extends RefCounted
class_name HWSectionCut
## Section plane manager for HWSceneView.
##
## Writes the section shader globals (hw_section_enabled, hw_section_pos, hw_section_normal)
## that the PBR materials use for clipping and for the bright cut-edge highlight band, and runs
## the scripted cutaway reveal: a section plane that sweeps along the X axis while the camera
## stays fixed. The manager holds the reveal state only; the view applies it to the layer pass.

var active: bool = false
var t: float = 0.0
var dur: float = 5.0
var from_pos: float = 9.5
var to_pos: float = -1.2
var pos: float = 9.5

func start(duration: float, start_pos: float, end_pos: float, reduced_motion: bool) -> void:
	active = true
	t = 0.0
	dur = maxf(0.1, duration)
	from_pos = start_pos
	to_pos = end_pos
	pos = start_pos
	if reduced_motion:
		t = dur

func cancel() -> void:
	active = false

func progress() -> float:
	return clampf(t / maxf(0.01, dur), 0.0, 1.0)

func tick(delta: float) -> bool:
	## Advance the sweep. Returns true when the reveal has just completed.
	t = minf(dur, t + delta)
	var p: float = progress()
	var e: float = p * p * (3.0 - 2.0 * p)
	pos = lerpf(from_pos, to_pos, e)
	if p >= 1.0:
		active = false
		pos = to_pos
		return true
	return false

func section_state(pinned: bool) -> Dictionary:
	## Section state to record in AppState.build while the reveal is running or after it stops.
	return {
		"enabled": true,
		"axis": "x",
		"position": pos if active else (to_pos if t >= dur else pos),
		"pinned": pinned,
		"reveal": smoothstep(0.36, 0.8, progress()),
	}

func reveal_build(build: Dictionary, fallback_section: Dictionary) -> Dictionary:
	## While the reveal sweeps, the rendered build uses the moving section plane and the reveal
	## fade, regardless of what the stored build says.
	if not active:
		return build
	var b: Dictionary = build.duplicate(true)
	if not b.has("section"):
		b["section"] = fallback_section.duplicate(true)
	b["section"]["enabled"] = true
	b["section"]["axis"] = "x"
	b["section"]["position"] = pos
	b["section"]["reveal"] = smoothstep(0.36, 0.8, progress())
	return b

static func apply_globals(b: Dictionary) -> void:
	var section: Dictionary = b.get("section", {})
	var section_active: bool = bool(section.get("enabled", false))
	var axis: String = str(section.get("axis", "x"))
	var position: float = float(section.get("position", 9.5))
	var normal := Vector3(1, 0, 0) if axis == "x" else Vector3(0, 0, 1)
	RenderingServer.global_shader_parameter_set("hw_section_enabled", 1.0 if section_active else 0.0)
	RenderingServer.global_shader_parameter_set("hw_section_normal", normal)
	RenderingServer.global_shader_parameter_set("hw_section_pos", position)
