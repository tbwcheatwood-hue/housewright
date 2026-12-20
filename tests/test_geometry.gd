extends RefCounted
## Deterministic geometry tests for the Woodland Cabin plan model.

const Geometry = preload("res://src/core/geometry.gd")
const Cabin = preload("res://src/core/cabin.gd")
const Schema = preload("res://src/core/schema.gd")

func _approx(a: float, b: float, tol: float = 0.001) -> bool:
	return absf(a - b) <= tol

func _codes(issues: Array) -> Array:
	return issues.map(func(i): return str(i.get("code", "")))

func _errors(project: Dictionary) -> Array:
	return Geometry.errors_only(Geometry.validate_project(project))

func _has_error(project: Dictionary, code: String) -> bool:
	return _codes(_errors(project)).has(code)

func _wall_by_id(project: Dictionary, id: String) -> Dictionary:
	return Geometry.find_wall(project, id)

func _opening_by_id(project: Dictionary, id: String) -> Dictionary:
	return Geometry.find_opening(project, id)

func run(report: Callable) -> void:
	var p: Dictionary = Cabin.build()
	_test_initial_rooms(report, p)
	_test_initial_validation(report, p)
	_test_wall_move_rooms(report, p)
	_test_wall_move_limits(report, p)
	_test_wall_move_invalid(report, p)
	_test_outer_wall_move(report, p)
	_test_openings(report, p)
	_test_wall_join_and_collision_rules(report, p)
	_test_furniture_ops(report, p)
	_test_units_and_formatting(report, p)
	_test_floor_derivation_rules(report, p)

func _test_initial_rooms(report: Callable, p: Dictionary) -> void:
	var comp: Dictionary = Geometry.compute_rooms(p)
	report.call("cabin derives four named rooms", comp["rooms"].size() == 4, "got %d" % comp["rooms"].size())
	var by_name: Dictionary = {}
	for r in comp["rooms"]:
		by_name[str(r["name"])] = r
	report.call("Bedroom 1 area is 9.03 m²", _approx(by_name.get("Bedroom 1", {}).get("areaM2", -1.0), 9.0294, 0.01), str(by_name.get("Bedroom 1", {}).get("areaM2", null)))
	report.call("Bath area is 7.99 m²", _approx(by_name.get("Bath", {}).get("areaM2", -1.0), 7.9864, 0.01), str(by_name.get("Bath", {}).get("areaM2", null)))
	report.call("Bedroom 2 area is 20.95 m²", _approx(by_name.get("Bedroom 2", {}).get("areaM2", -1.0), 20.9494, 0.01), str(by_name.get("Bedroom 2", {}).get("areaM2", null)))
	report.call("Kitchen & Living area is 58.15 m²", _approx(by_name.get("Kitchen & Living", {}).get("areaM2", -1.0), 58.1504, 0.01), str(by_name.get("Kitchen & Living", {}).get("areaM2", null)))
	report.call("total interior area is 96.12 m²", _approx(comp["totalAreaM2"], 96.1156, 0.01), str(comp["totalAreaM2"]))
	report.call("total interior area is about 1,035 sq ft", _approx(comp["totalAreaFt2"], 1034.6, 0.5), str(comp["totalAreaFt2"]))
	report.call("deck area is 36.96 m²", _approx(comp["deckAreaM2"], 36.96, 0.01), str(comp["deckAreaM2"]))
	report.call("room computation reports ok", bool(comp["ok"]) and comp["issues"].is_empty())
	var again: Dictionary = Geometry.compute_rooms(p.duplicate(true))
	report.call("room derivation is deterministic", again["totalAreaM2"] == comp["totalAreaM2"] and again["rooms"].map(func(r): return r["id"]) == comp["rooms"].map(func(r): return r["id"]))
	# Cell sums must equal reported room area.
	var cell_sum := 0.0
	for c in by_name["Bedroom 2"]["cells"]:
		cell_sum += c.size.x * c.size.y
	report.call("room cells sum to room area", _approx(cell_sum, by_name["Bedroom 2"]["areaM2"], 1e-6))

func _test_initial_validation(report: Callable, p: Dictionary) -> void:
	var issues: Array = Geometry.validate_project(p)
	report.call("shipped cabin validates without errors or warnings", issues.is_empty(), str(_codes(issues)))
	report.call("shipped cabin has seven walls", p["walls"].size() == 7)
	report.call("shipped cabin has fourteen openings", p["openings"].size() == 14, str(p["openings"].size()))
	report.call("all wall IDs are unique", _unique_ids(p["walls"]))
	report.call("all opening IDs are unique", _unique_ids(p["openings"]))
	report.call("all furniture IDs are unique", _unique_ids(p["furniture"]))
	report.call("all room IDs are unique", _unique_ids(p["rooms"]))

func _unique_ids(items: Array) -> bool:
	var seen: Dictionary = {}
	for it in items:
		var id := str(it.get("id", ""))
		if id == "" or seen.has(id):
			return false
		seen[id] = true
	return true

func _test_wall_move_rooms(report: Callable, p: Dictionary) -> void:
	var before_comp: Dictionary = Geometry.compute_rooms(p)
	var next: Dictionary = Geometry.apply_wall_move(p, "w-feature", Vector2(0.0, -0.4))
	report.call("apply_wall_move does not mutate the input project", _approx(_wall_by_id(p, "w-feature")["a"][1], -0.75, 1e-9) and _approx(_opening_by_id(p, "o-bed1-door")["offset"], 1.75, 1e-9))
	var moved: Dictionary = _wall_by_id(next, "w-feature")
	report.call("feature wall moved on the z axis", _approx(moved["a"][1], -1.15) and _approx(moved["b"][1], -1.15))
	report.call("feature wall X endpoints stay on the outer walls", _approx(moved["a"][0], -6.6) and _approx(moved["b"][0], 6.6))
	report.call("bedroom 1 / bath T-junction follows the moved wall", _approx(_wall_by_id(next, "w-bed1-bath")["b"][1], -1.15))
	report.call("bath / bedroom 2 T-junction follows the moved wall", _approx(_wall_by_id(next, "w-bath-bed2")["b"][1], -1.15))
	report.call("outer wall endpoints do not follow an interior wall slide", _approx(_wall_by_id(next, "w-west")["b"][1], -3.9) and _approx(_wall_by_id(next, "w-east")["a"][1], -3.9))
	report.call("bedroom 1 door keeps its offset on the moved wall", _approx(_opening_by_id(next, "o-bed1-door")["offset"], 1.75))
	report.call("bath door keeps its offset on the moved wall", _approx(_opening_by_id(next, "o-bath-door")["offset"], 4.6))
	report.call("bedroom 2 door keeps its offset on the moved wall", _approx(_opening_by_id(next, "o-bed2-door")["offset"], 7.45))
	var door_center: Vector2 = Geometry.opening_center(next, _opening_by_id(next, "o-bed1-door"))
	report.call("bedroom 1 door centre stays attached to the moved wall", _approx(door_center.y, -1.15) and _approx(door_center.x, -6.6 + 1.75))
	report.call("moved plan validates with no errors", _errors(next).is_empty(), str(_codes(_errors(next))))
	var after: Dictionary = Geometry.compute_rooms(next)
	var b: Dictionary = {}
	var a: Dictionary = {}
	for r in before_comp["rooms"]:
		b[str(r["name"])] = r["areaM2"]
	for r in after["rooms"]:
		a[str(r["name"])] = r["areaM2"]
	report.call("moving the wall shrinks the three north rooms", a["Bedroom 1"] < b["Bedroom 1"] and a["Bath"] < b["Bath"] and a["Bedroom 2"] < b["Bedroom 2"])
	report.call("moving the wall grows Kitchen & Living", a["Kitchen & Living"] > b["Kitchen & Living"])
	report.call("all four rooms remain after the move", after["rooms"].size() == 4)
	report.call("Bedroom 1 loses 0.40 m of depth", _approx(b["Bedroom 1"] - a["Bedroom 1"], 3.03 * 0.40, 0.01), "%.4f" % (b["Bedroom 1"] - a["Bedroom 1"]))
	report.call("total area change stays small and finite", absf(after["totalAreaM2"] - before_comp["totalAreaM2"]) < 0.2, str(after["totalAreaM2"] - before_comp["totalAreaM2"]))

func _test_wall_move_limits(report: Callable, p: Dictionary) -> void:
	# Slide north to z = -1.30 (delta -0.55, as in the first-run tour).
	var north: Dictionary = Geometry.apply_wall_move(p, "w-feature", Vector2(0.0, -0.55))
	report.call("feature wall slides north to z=-1.30 and stays valid", _errors(north).is_empty(), str(_codes(_errors(north))))
	var comp_n: Dictionary = Geometry.compute_rooms(north)
	report.call("z=-1.30 keeps four rooms", comp_n["rooms"].size() == 4)
	report.call("z=-1.30 keeps Bedroom 2 seed inside its room", comp_n["rooms"].any(func(r): return r["id"] == "room-bed2"))
	report.call("z=-1.30 moves all three doors with the wall", _approx(Geometry.opening_center(north, _opening_by_id(north, "o-bath-door")).y, -1.30) and _approx(Geometry.opening_center(north, _opening_by_id(north, "o-bed2-door")).y, -1.30))
	# Slide south to z = 0.10 (delta +0.85).
	var south: Dictionary = Geometry.apply_wall_move(p, "w-feature", Vector2(0.0, 0.85))
	report.call("feature wall slides south to z=0.10 and stays valid", _errors(south).is_empty(), str(_codes(_errors(south))))
	var comp_s: Dictionary = Geometry.compute_rooms(south)
	report.call("z=0.10 keeps four rooms", comp_s["rooms"].size() == 4)
	report.call("z=0.10 leaves openings attached and valid", _errors(south).is_empty(), str(_codes(_errors(south))))
	report.call("z=0.10 warns that the refrigerator overlaps the moved wall", _codes(Geometry.validate_project(south)).has("furniture_hits_wall"), str(_codes(Geometry.validate_project(south))))
	# Moving by zero returns an equal copy.
	var same: Dictionary = Geometry.apply_wall_move(p, "w-feature", Vector2.ZERO)
	report.call("zero wall delta is a safe no-op copy", same == p and not is_same(same, p))

func _test_wall_move_invalid(report: Callable, p: Dictionary) -> void:
	# Slide far north to z = -2.35 (delta -1.60): the rooms can no longer be kept.
	var bad: Dictionary = Geometry.apply_wall_move(p, "w-feature", Vector2(0.0, -1.6))
	var errs: Array = _errors(bad)
	report.call("invalid wall move to z=-2.35 is rejected", not errs.is_empty())
	var codes: Array = _codes(errs)
	report.call("invalid wall move reports a room conflict", codes.has("rooms_merged") or codes.has("room_seed_invalid"), str(codes))
	var messages: String = Geometry.errors_text(errs)
	report.call("room conflict explanation is readable", messages.contains("share one open space") or messages.contains("enclosed floor area"), messages)
	# A fancier version of the same move must also be rejected.
	var bad2: Dictionary = Geometry.apply_wall_move(p, "w-feature", Vector2(0.0, -2.8))
	report.call("extreme wall move is rejected", not _errors(bad2).is_empty())
	# Moving a wall along its own axis twists perpendicular T-junctions into an angle.
	var along: Dictionary = Geometry.apply_wall_move(p, "w-west", Vector2(0.0, 0.3))
	var along_errors: Array = _codes(_errors(along))
	report.call("moving a wall along its own axis is rejected before it can bend a join", along_errors.has("wall_angled") or along_errors.has("wall_joint_invalid"), str(along_errors))
	# Moving the west wall inward (perpendicular) carries its corners and T-junction.
	var wall_bad: Dictionary = Geometry.apply_wall_move(p, "w-west", Vector2(0.3, 0.0))
	report.call("moving the west wall inward by 0.3 m keeps every joint valid", _errors(wall_bad).is_empty(), str(_codes(_errors(wall_bad))))
	# Unknown IDs do nothing.
	var unknown: Dictionary = Geometry.apply_wall_move(p, "does-not-exist", Vector2(1.0, 1.0))
	report.call("unknown wall move returns an unchanged copy", unknown == p)

func _test_outer_wall_move(report: Callable, p: Dictionary) -> void:
	var next: Dictionary = Geometry.apply_wall_move(p, "w-north", Vector2(0.0, -0.4))
	report.call("moving the north wall carries the corner endpoints", _approx(_wall_by_id(next, "w-east")["a"][1], -4.3) and _approx(_wall_by_id(next, "w-west")["b"][1], -4.3))
	report.call("moving the north wall carries interior partition ends", _approx(_wall_by_id(next, "w-bed1-bath")["a"][1], -4.3) and _approx(_wall_by_id(next, "w-bath-bed2")["a"][1], -4.3))
	report.call("north wall stays joined and valid after a 0.4 m move", _errors(next).is_empty(), str(_codes(_errors(next))))
	var comp: Dictionary = Geometry.compute_rooms(next)
	var before_comp: Dictionary = Geometry.compute_rooms(p)
	var nb: Dictionary = {}
	var na: Dictionary = {}
	for r in before_comp["rooms"]:
		nb[str(r["name"])] = r["areaM2"]
	for r in comp["rooms"]:
		na[str(r["name"])] = r["areaM2"]
	report.call("north wall move grows the three north rooms", comp["rooms"].size() == 4 and na["Bedroom 1"] > nb["Bedroom 1"] and na["Bath"] > nb["Bath"] and na["Bedroom 2"] > nb["Bedroom 2"])
	report.call("north wall move leaves the living room unchanged", _approx(na["Kitchen & Living"], nb["Kitchen & Living"], 0.0001))
	report.call("north wall move grows total area by the added strip", _approx(comp["totalAreaM2"] - before_comp["totalAreaM2"], 12.74 * 0.4, 0.01), str(comp["totalAreaM2"] - before_comp["totalAreaM2"]))
	# East wall grows/shrinks the feature wall endpoint.
	var east: Dictionary = Geometry.apply_wall_move(p, "w-east", Vector2(0.3, 0.0))
	report.call("moving the east wall carries the feature wall endpoint", _approx(_wall_by_id(east, "w-feature")["b"][0], 6.9))
	report.call("east wall move remains valid", _errors(east).is_empty(), str(_codes(_errors(east))))

func _test_openings(report: Callable, p: Dictionary) -> void:
	# Door too close to a join.
	var near: Dictionary = Geometry.apply_opening_edit(p, "o-bed1-door", {"offset": 0.55, "width": 0.9})
	var ne := _errors(near)
	report.call("door at 0.55 m offset (too close to join) is rejected", _codes(ne).has("opening_near_join"), str(_codes(ne)))
	report.call("door near join explanation names the opening and clearance", Geometry.errors_text(ne).contains("Bedroom 1 door") and Geometry.errors_text(ne).contains("too close to the wall join"), Geometry.errors_text(ne))
	report.call("failed opening edit does not mutate the input", _approx(_opening_by_id(p, "o-bed1-door")["offset"], 1.75, 1e-9))
	# Right-hand join.
	var near_end: Dictionary = Geometry.apply_opening_edit(p, "o-bed2-door", {"offset": 12.75, "width": 0.9})
	report.call("door too close to the far join is rejected", _has_error(near_end, "opening_near_join"))
	# Valid move keeps clearance.
	var ok: Dictionary = Geometry.apply_opening_edit(p, "o-bed1-door", {"offset": 2.0})
	report.call("door moved to 2.0 m offset is valid", _errors(ok).is_empty(), str(_codes(_errors(ok))))
	# Too tall, too narrow, too short.
	var tall: Dictionary = Geometry.apply_opening_edit(p, "o-bed1-north", {"height": 3.0})
	report.call("window taller than its wall is rejected", _has_error(tall, "opening_too_tall"))
	var narrow: Dictionary = Geometry.apply_opening_edit(p, "o-bed1-door", {"width": 0.3})
	report.call("door narrower than 0.6 m is rejected", _has_error(narrow, "opening_too_narrow"))
	var thin: Dictionary = Geometry.apply_opening_edit(p, "o-bath-north", {"width": 0.1})
	report.call("window narrower than 0.3 m is rejected", _has_error(thin, "opening_too_narrow"))
	var short_o: Dictionary = Geometry.apply_opening_edit(p, "o-bath-north", {"height": 0.1})
	report.call("opening shorter than 0.25 m is rejected", _has_error(short_o, "opening_too_short"))
	var missing_host: Dictionary = Geometry.apply_opening_edit(p, "o-bath-north", {"wallId": "nope"})
	report.call("opening with a missing host wall is rejected", _has_error(missing_host, "opening_host_missing"))
	# Overlap with another opening on the same wall.
	var overlap: Dictionary = Geometry.apply_opening_edit(p, "o-bed2-north-a", {"offset": 10.2})
	var oe := _errors(overlap)
	report.call("overlapping windows on the north wall are rejected", _codes(oe).has("openings_overlap"), str(_codes(oe)))
	report.call("overlap explanation asks for 0.10 m between openings", Geometry.errors_text(oe).contains("0.10 m"), Geometry.errors_text(oe))
	# Exact touching within 0.10 m gap is also rejected; a 0.10 m gap is accepted.
	var touching: Dictionary = Geometry.apply_opening_edit(p, "o-bed2-north-a", {"offset": 9.8})
	report.call("windows with less than 0.10 m between them are rejected", _has_error(touching, "openings_overlap"), "center x=%.2f" % (-6.6 + 9.8))
	# Door moving with the wall keeps its lock/clearance at z=-1.30.
	var moved: Dictionary = Geometry.apply_wall_move(p, "w-feature", Vector2(0.0, -0.55))
	report.call("all feature-wall doors survive the valid slide", _errors(moved).is_empty(), str(_codes(_errors(moved))))
	var spans: Array = Geometry.opening_world_span(moved, _opening_by_id(moved, "o-bed2-door"))
	report.call("bedroom 2 door world span sits on the moved wall", _approx(spans[0].y, -1.30) and _approx(spans[1].y, -1.30) and _approx(spans[1].x - spans[0].x, 0.9))
	# Deleting a door does not change room areas (openings are not room boundaries).
	var removed: Dictionary = Geometry.remove_object(p, "opening", "o-bath-door")
	report.call("removing a door leaves the project valid", _errors(removed).is_empty(), str(_codes(_errors(removed))))
	report.call("removing a door leaves room areas unchanged", _approx(Geometry.compute_rooms(removed)["totalAreaM2"], Geometry.compute_rooms(p)["totalAreaM2"], 1e-9))
	report.call("removing an opening does not mutate the input", Geometry.find_opening(p, "o-bath-door") != {})

func _test_wall_join_and_collision_rules(report: Callable, p: Dictionary) -> void:
	# Detached free end.
	var detached: Dictionary = Geometry.apply_wall_endpoint(p, "w-feature", "a", Vector2(-5.2, -0.75))
	report.call("pulling the feature wall end off the west wall is rejected", _has_error(detached, "wall_joint_invalid"), str(_codes(_errors(detached))))
	# Crossing wall through the middle.
	var crossing: Dictionary = p.duplicate(true)
	crossing["walls"].append({"id": "w-cross", "name": "Cross wall", "a": [-1.0, -3.9], "b": [-1.0, 3.9], "thickness": 0.12, "height": 3.0, "kind": "interior", "exteriorMaterial": "plaster", "interiorMaterial": "plaster"})
	report.call("a wall crossing an existing wall is rejected", _has_error(crossing, "walls_cross"), str(_codes(_errors(crossing))))
	# Collinear duplicate overlapping wall.
	var overlap: Dictionary = p.duplicate(true)
	overlap["walls"].append({"id": "w-dup", "name": "Duplicate wall", "a": [-2.0, -0.75], "b": [2.0, -0.75], "thickness": 0.12, "height": 3.0, "kind": "interior", "exteriorMaterial": "plaster", "interiorMaterial": "plaster"})
	report.call("two walls lying on each other are rejected", _has_error(overlap, "walls_overlap"), str(_codes(_errors(overlap))))
	# Too short wall.
	var tiny: Dictionary = p.duplicate(true)
	tiny["walls"].append({"id": "w-tiny", "name": "Tiny wall", "a": [2.0, 2.0], "b": [2.1, 2.0], "thickness": 0.12, "height": 3.0, "kind": "interior", "exteriorMaterial": "plaster", "interiorMaterial": "plaster"})
	report.call("a wall shorter than 0.25 m is rejected", _has_error(tiny, "wall_too_short"))
	# Angled walls are clearly unsupported rather than silently accepted.
	var angled: Dictionary = p.duplicate(true)
	angled["walls"].append({"id": "w-angle", "name": "Angled wall", "a": [2.0, 2.0], "b": [3.0, 2.6], "thickness": 0.12, "height": 3.0, "kind": "interior", "exteriorMaterial": "plaster", "interiorMaterial": "plaster"})
	report.call("an angled wall is rejected with a clear code", _has_error(angled, "wall_angled"))
	# Moving a wall so furniture would be crushed yields warnings, not silent deletion.
	var crush: Dictionary = Geometry.apply_wall_move(p, "w-feature", Vector2(0.0, -0.62))
	var issues: Array = Geometry.validate_project(crush)
	report.call("a move that pushes into furniture adds warnings but does not delete furniture", _errors(crush).is_empty() and _codes(issues).has("furniture_hits_wall"), str(_codes(issues)))

func _test_furniture_ops(report: Callable, p: Dictionary) -> void:
	var before_count: int = p["furniture"].size()
	var moved: Dictionary = Geometry.apply_furniture_move(p, "stool-a", Vector2(-2.5, 0.6))
	var item: Dictionary = Geometry.find_furniture(moved, "stool-a")
	report.call("furniture move updates only position", _approx(item["position"][0], -2.5) and _approx(item["position"][1], 0.6) and _approx(Geometry.find_furniture(p, "stool-a")["position"][0], -2.98))
	var rotated: Dictionary = Geometry.apply_furniture_move(moved, "stool-a", Vector2(-2.5, 0.6), PI * 0.5)
	report.call("furniture move can set rotation", _approx(Geometry.find_furniture(rotated, "stool-a")["rotation"], PI * 0.5, 1e-6))
	var edited: Dictionary = Geometry.apply_furniture_edit(p, "stool-a", {"rotation": deg_to_rad(45.0), "width": 0.4})
	report.call("furniture edit updates supplied fields only", _approx(Geometry.find_furniture(edited, "stool-a")["width"], 0.4) and _approx(Geometry.find_furniture(edited, "stool-a")["height"], 0.67))
	var placed: Dictionary = Geometry.add_furniture(p, {"id": "new-table-test", "type": "side-table", "name": "Side table", "position": [2.0, 3.0], "rotation": 0.0, "width": 0.5, "depth": 0.5, "height": 0.55, "material": "oak-furniture", "elevation": 0.0})
	report.call("add_furniture appends a new stable-ID item", placed["furniture"].size() == before_count + 1 and Geometry.find_furniture(placed, "new-table-test").size() > 0)
	report.call("add_furniture does not mutate the input", p["furniture"].size() == before_count)
	report.call("added furniture keeps the plan valid", _errors(placed).is_empty(), str(_codes(_errors(placed))))
	var removed: Dictionary = Geometry.remove_object(placed, "furniture", "new-table-test")
	report.call("remove furniture removes only that item", removed["furniture"].size() == before_count and Geometry.find_furniture(removed, "new-table-test").is_empty())
	# Footprint reflects rotation.
	var stool: Dictionary = Geometry.find_furniture(p, "stool-a")
	var fp: PackedVector2Array = Geometry.furniture_footprint(stool)
	report.call("furniture footprint returns four corners", fp.size() == 4)
	var sofa: Dictionary = Geometry.find_furniture(p, "living-sofa")
	var sofa_rect: Rect2 = Geometry._furniture_rect(sofa)
	report.call("rotated sofa footprint swaps width and depth", _approx(sofa_rect.size.x, sofa["depth"], 0.01) and _approx(sofa_rect.size.y, sofa["width"], 0.01), str(sofa_rect.size))
	# Missing furniture ID is harmless.
	var no_op: Dictionary = Geometry.apply_furniture_move(p, "missing-id", Vector2.ZERO)
	report.call("unknown furniture move is a harmless copy", no_op == p)

func _test_units_and_formatting(report: Callable, p: Dictionary) -> void:
	var comp: Dictionary = Geometry.compute_rooms(p)
	report.call("area formats as imperial square feet", Geometry.format_area(comp["totalAreaM2"], "imperial") == "1,035 sq ft", Geometry.format_area(comp["totalAreaM2"], "imperial"))
	report.call("area formats as metric square metres", Geometry.format_area(comp["totalAreaM2"], "metric") == "96.1 m²", Geometry.format_area(comp["totalAreaM2"], "metric"))
	report.call("deck area formats as 398 sq ft", Geometry.format_area(comp["deckAreaM2"], "imperial") == "398 sq ft", Geometry.format_area(comp["deckAreaM2"], "imperial"))
	report.call("13.2 m formats as 43' 4\"", Geometry.format_feet_inches(13.2) == "43' 4\"", Geometry.format_feet_inches(13.2))
	report.call("negative delta formats with a single sign", Geometry.format_feet_inches(-0.35) == "-1' 2\"", Geometry.format_feet_inches(-0.35))
	report.call("metric length formats to two decimals", Geometry.format_length(13.2, "metric") == "13.20 m", Geometry.format_length(13.2, "metric"))
	report.call("length both-format reads clearly", Geometry.format_length_both(3.0) == "9' 10\" · 3.00 m", Geometry.format_length_both(3.0))
	# Parsing round-trips.
	report.call("parse 12' 6\" returns 3.81 m", _approx(Geometry.parse_length("12' 6\"", "imperial"), 3.81, 0.001), str(Geometry.parse_length("12' 6\"", "imperial")))
	report.call("parse 5 ft 10 in returns 1.778 m", _approx(Geometry.parse_length("5 ft 10 in", "imperial"), 1.778, 0.001), str(Geometry.parse_length("5 ft 10 in", "imperial")))
	report.call("parse 72 in returns 1.8288 m", _approx(Geometry.parse_length("72 in", "imperial"), 1.8288, 0.001), str(Geometry.parse_length("72 in", "imperial")))
	report.call("parse bare 12 in imperial means 12 feet", _approx(Geometry.parse_length("12", "imperial"), 12.0 / Geometry.FEET_PER_M, 0.001), str(Geometry.parse_length("12", "imperial")))
	report.call("parse negative feet/inches keeps the sign", _approx(Geometry.parse_length("-1' 2\"", "imperial"), -0.3556, 0.001), str(Geometry.parse_length("-1' 2\"", "imperial")))
	report.call("parse 350 cm returns 3.5 m", _approx(Geometry.parse_length("350 cm", "metric"), 3.5, 0.0001))
	report.call("parse 2400 mm returns 2.4 m", _approx(Geometry.parse_length("2400mm", "metric"), 2.4, 0.0001))
	report.call("parse bare 3.2 in metric means metres", _approx(Geometry.parse_length("3.2", "metric"), 3.2, 0.0001))
	report.call("parse negative -0.35 m keeps the sign", _approx(Geometry.parse_length("-0.35", "metric"), -0.35, 0.0001))
	report.call("curly primes parse 12′ 6″", _approx(Geometry.parse_length("12′ 6″", "imperial"), 3.81, 0.001), str(Geometry.parse_length("12′ 6″", "imperial")))
	report.call("garbage length text returns NAN", is_nan(Geometry.parse_length("not a length", "metric")) and is_nan(Geometry.parse_length("abc", "imperial")))
	# Switching display units must not change numeric geometry.
	var metric_p: Dictionary = p.duplicate(true)
	metric_p["displayUnits"] = "metric"
	report.call("display unit switch leaves all stored geometry identical", Geometry.compute_rooms(metric_p)["totalAreaM2"] == comp["totalAreaM2"] and Geometry.wall_len(Geometry.find_wall(metric_p, "w-feature")) == Geometry.wall_len(Geometry.find_wall(p, "w-feature")))
	report.call("snap helper leaves values on grid", _approx(Geometry.round_to(1.234, 0.05), 1.25, 1e-6))

func _test_floor_derivation_rules(report: Callable, p: Dictionary) -> void:
	# Changing floor finish does not change areas or walls.
	var changed: Dictionary = p.duplicate(true)
	Geometry.find_room(changed, "room-bath")["floorMaterial"] = "plaster"
	report.call("changing a floor finish keeps validation clean", _errors(changed).is_empty())
	report.call("changing a floor finish keeps the same area", _approx(Geometry.compute_rooms(changed)["totalAreaM2"], Geometry.compute_rooms(p)["totalAreaM2"], 1e-9))
	# Rooms are not stored areas; a forged area in the document is ignored.
	var forged: Dictionary = p.duplicate(true)
	Geometry.find_room(forged, "room-bed1")["area"] = 999.0
	report.call("derived room area ignores any stored area value", _approx(Geometry.compute_rooms(forged)["rooms"][0]["areaM2"], 9.0294, 0.01))
	# Removing a room label merges no walls, just leaves the space unnamed.
	var unlabeled: Dictionary = p.duplicate(true)
	unlabeled["rooms"] = unlabeled["rooms"].filter(func(r): return r["id"] != "room-bath")
	var uc: Dictionary = Geometry.compute_rooms(unlabeled)
	report.call("removing a room label reduces labelled area visibly", uc["rooms"].size() == 3 and uc["totalAreaM2"] < Geometry.compute_rooms(p)["totalAreaM2"])
	# Exterior bounds cover the full cabin footprint.
	var b: Rect2 = Geometry.exterior_bounds(p)
	report.call("exterior bounds cover the 13.2 × 7.8 m footprint", _approx(b.size.x, 13.2, 0.001) and _approx(b.size.y, 7.8, 0.001), str(b))
