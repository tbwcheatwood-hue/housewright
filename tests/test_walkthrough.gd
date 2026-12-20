extends RefCounted
## Walkthrough tests: first-person collision and floor heights derived from the project,
## bookmarks and the rendering-only presets (light, quality, effects, photo).

const Schema = preload("res://src/core/schema.gd")
const Cabin = preload("res://src/core/cabin.gd")
const Geometry = preload("res://src/core/geometry.gd")
const Collision = preload("res://src/walkthrough/collision.gd")

func run(report: Callable) -> void:
	var p: Dictionary = Cabin.build()
	var world: Dictionary = Collision.build(p)
	report.call("collision world is built from the project", not world.is_empty() and world.get("rects", []).size() > 20, str(world.get("rects", []).size()))
	report.call("collision radius is a person-width 0.24 m", absf(float(world.get("radius", 0.0)) - 0.24) < 0.0001)

	# --- Interior partition: solid part blocks, doors let you walk through.
	var solid_start := Vector2(-3.0, -0.2)
	var solid_hit: Vector2 = Collision.resolve_move(world, solid_start, Vector2(0.0, -1.0))
	report.call("solid partition stops first-person movement", solid_hit.y > -0.55 and solid_hit.y < -0.3, "ended z=%.3f" % solid_hit.y)
	var door_x: float = -6.6 + 1.75
	var door_start := Vector2(door_x, -0.2)
	var door_end: Vector2 = Collision.resolve_move(world, door_start, Vector2(0.0, -1.0))
	report.call("bedroom door lets you walk through the partition", door_end.y < -0.95, "ended z=%.3f" % door_end.y)
	var bath_x: float = -6.6 + 4.6
	var bath_end: Vector2 = Collision.resolve_move(world, Vector2(bath_x, -0.2), Vector2(0.0, -1.0))
	report.call("bath door lets you walk through the partition", bath_end.y < -0.95, "ended z=%.3f" % bath_end.y)
	var bed2_x: float = -6.6 + 7.45
	var bed2_end: Vector2 = Collision.resolve_move(world, Vector2(bed2_x, -0.2), Vector2(0.0, -1.0))
	report.call("bedroom 2 door lets you walk through the partition", bed2_end.y < -0.95, "ended z=%.3f" % bed2_end.y)

	# --- Windows and glazed sliders block; exterior door at floor level passes.
	var north_win_x: float = -6.6 + 1.6
	var win_end: Vector2 = Collision.resolve_move(world, Vector2(north_win_x, -2.6), Vector2(0.0, -2.0))
	report.call("bedroom north window blocks movement", win_end.y > -3.62, "ended z=%.3f" % win_end.y)
	var slider_center := Vector2(-6.6 + 9.4, 3.9)
	var slider_end: Vector2 = Collision.resolve_move(world, Vector2(slider_center.x, 2.6), Vector2(0.0, 2.2))
	report.call("living room sliders block movement", slider_end.y < 3.65, "ended z=%.3f" % slider_end.y)
	report.call("slider centre is a blocked spot", Collision.spot_blocked(world, slider_center))
	var deck_door := Vector2(-6.6 + 5.0, 3.9)
	var deck_end: Vector2 = Collision.resolve_move(world, Vector2(deck_door.x, 2.8), Vector2(0.0, 1.8))
	report.call("deck door opens a path from living room to deck", deck_end.y > 4.2, "ended z=%.3f" % deck_end.y)
	report.call("deck door centre is not blocked", not Collision.spot_blocked(world, deck_door))

	# --- Furniture blocks, rugs do not.
	var fridge_blocked := Collision.spot_blocked(world, Vector2(-6.0, -0.15))
	report.call("floor-standing furniture blocks movement", fridge_blocked)
	var living_open := not Collision.spot_blocked(world, Vector2(3.5, 1.0))
	report.call("open living floor is walkable", living_open)

	# --- Deck railings block; the steps gap opens; steps ramp down to grade.
	report.call("deck side railing blocks", Collision.spot_blocked(world, Vector2(-5.4, 5.5)))
	var steps: Dictionary = world.get("steps", {})
	var step_x: float = float(steps.get("x", 0.4))
	var step_z: float = float(steps.get("z", 7.2))
	report.call("steps gap in the south railing is open", not Collision.spot_blocked(world, Vector2(step_x, step_z + 0.05)))
	var deck_mid_y: float = Collision.floor_height_at(world, Vector2(step_x, step_z - 1.0))
	var step_top_y: float = Collision.floor_height_at(world, Vector2(step_x, step_z + 0.05))
	var step_mid_y: float = Collision.floor_height_at(world, Vector2(step_x, step_z + 0.5))
	var grade_y: float = Collision.floor_height_at(world, Vector2(step_x, step_z + 1.4))
	report.call("floor height inside the cabin is the finished floor", absf(Collision.floor_height_at(world, Vector2(0.0, 0.5)) - Schema.FLOOR_Y) < 0.001)
	report.call("floor height on the deck is the deck surface", absf(Collision.floor_height_at(world, Vector2(-2.0, 5.2)) - Schema.DECK_Y) < 0.001)
	report.call("steps ramp down from deck to grade", step_top_y <= Schema.DECK_Y + 0.001 and step_top_y > Schema.DECK_Y - 0.05 and step_mid_y < step_top_y and step_mid_y > grade_y and absf(grade_y) < 0.001, "top=%.3f mid=%.3f grade=%.3f" % [step_top_y, step_mid_y, grade_y])
	report.call("ground beyond the steps is grade", absf(Collision.floor_height_at(world, Vector2(-3.0, 11.0))) < 0.001)
	report.call("floor heights do not depend on the camera", absf(deck_mid_y - Schema.DECK_Y) < 0.001)

	# --- Circle boundary and empty world safety.
	var edge: Vector2 = Collision.resolve_move(world, Vector2(25.5, 0.0), Vector2(6.0, 0.0))
	report.call("walk stays inside the soft site boundary", edge.length() <= float(world.get("world_radius", 26.0)) + 0.001, str(edge))
	report.call("empty world move is a safe no-op", Collision.resolve_move({}, Vector2(1.0, 2.0), Vector2(1.0, 0.0)) == Vector2(1.0, 2.0))

	# --- Collision follows an edited project: slide the partition 0.35 m south.
	var moved: Dictionary = Geometry.apply_wall_move(p, "w-feature", Vector2(0.0, 0.35))
	var world2: Dictionary = Collision.build(moved)
	var before_hit: Vector2 = Collision.resolve_move(world, Vector2(-3.0, -0.2), Vector2(0.0, -1.0))
	var after_hit: Vector2 = Collision.resolve_move(world2, Vector2(-3.0, -0.2), Vector2(0.0, -1.0))
	report.call("collision moves with the edited partition", after_hit.y > before_hit.y + 0.25, "before=%.3f after=%.3f" % [before_hit.y, after_hit.y])
	var moved_door_x: float = -6.6 + 1.75
	report.call("doors stay walkable after the partition moves", Collision.resolve_move(world2, Vector2(moved_door_x, 0.4), Vector2(0.0, -1.3)).y < -0.55, str(Collision.resolve_move(world2, Vector2(moved_door_x, 0.4), Vector2(0.0, -1.3))))
	report.call("collision building does not mutate the project", Geometry.find_wall(p, "w-feature")["a"][1] == -0.75)

	# --- Bookmarks required by the brief.
	var cams: Dictionary = {}
	for c in p.get("cameras", []):
		cams[str(c.get("id", ""))] = c
	for req in [["cam-approach", "Approach"], ["cam-kitchen", "Kitchen"], ["cam-living", "Living Room"], ["cam-deck", "Deck"]]:
		var cam: Dictionary = cams.get(req[0], {})
		report.call("bookmark %s exists and is named %s" % [req[0], req[1]], not cam.is_empty() and str(cam.get("name", "")) == req[1], str(cam.get("name", "")))
	var kitchen: Dictionary = cams.get("cam-kitchen", {})
	var living: Dictionary = cams.get("cam-living", {})
	report.call("kitchen bookmark is an eye-height first-person view", str(kitchen.get("mode", "")) == "walk" and float(kitchen["position"][1]) > 1.5 and float(kitchen["position"][1]) < 2.2)
	report.call("living room bookmark is an eye-height first-person view", str(living.get("mode", "")) == "walk" and float(living["position"][1]) > 1.5 and float(living["position"][1]) < 2.2)
	var ktarget: Array = kitchen.get("target", [0, 0, 0])
	report.call("kitchen sightline looks toward the deck sliders", float(ktarget[0]) > float(kitchen["position"][0]) + 5.0, str(ktarget))
	var cut: Dictionary = cams.get("cam-cutaway", {})
	var deck: Dictionary = cams.get("cam-deck", {})
	report.call("cutaway camera is fixed to the deck pose", cut.get("position", []) == deck.get("position", []) and cut.get("target", []) == deck.get("target", []) and is_equal_approx(float(cut.get("fov", 0.0)), float(deck.get("fov", -1.0))))
	report.call("cutaway camera has golden lighting", str(cut.get("lighting", "")) == "golden")
	report.call("build overview camera exists", not cams.get("cam-build", {}).is_empty() and str(cams["cam-build"].get("mode", "")) == "orbit")
	report.call("plan camera is separate from walkthrough bookmarks", str(p.get("planCameraId", "")) == "cam-plan" and str(p.get("defaultCameraId", "")) == "cam-approach")
	report.call("every bookmark pose sits above the terrain", cams.values().all(func(c): return float(c["position"][1]) > 1.0 and float(c["fov"]) >= 24.0 and float(c["fov"]) <= 95.0))
	var valid_modes := true
	for c in cams.values():
		if not ["orbit", "walk"].has(str(c.get("mode", ""))):
			valid_modes = false
	report.call("all camera modes are orbit or walk", valid_modes)

	# --- Rendering-only presets and defaults.
	var v: Dictionary = Schema.default_view()
	report.call("three light presets exist", Schema.LIGHTING_PRESETS == ["daylight", "golden", "night"])
	report.call("three quality presets exist", Schema.QUALITY_PRESETS == ["edit", "showcase", "capture"])
	report.call("photo resolutions cover 1080p, 1440p and 4K", Schema.PHOTO_RESOLUTIONS == ["1920x1080", "2560x1440", "3840x2160"])
	report.call("default view is orbit at golden hour", str(v.get("cameraMode", "")) == "orbit" and str(v.get("lighting", "")) == "golden")
	report.call("photo mode starts closed", bool(v.get("photoMode", true)) == false)
	var eff: Dictionary = v.get("effects", {})
	report.call("effects include shadows, AO, bloom, fog, shafts, reflections and DOF", ["shadows", "ao", "bloom", "fog", "lightShafts", "reflections", "dof"].all(func(k): return eff.has(k)))
	report.call("DOF is off by default, other effects on", bool(eff.get("dof", true)) == false and bool(eff.get("shadows", false)) and bool(eff.get("ao", false)) and bool(eff.get("reflections", false)))
	var photo: Dictionary = v.get("photo", {})
	report.call("photo defaults cover exposure, FOV, focus, f-stop and resolution", photo.has("exposure") and photo.has("fov") and photo.has("focusDistance") and photo.has("fStop") and photo.has("resolution"))
	report.call("view state never appears in the project document", not p.has("lighting") and not p.has("view") and not p.has("quality") and not p.has("photoMode"))
