extends RefCounted
class_name HWVisionTrace
## Optional local vision underlay assistant.
##
## Sends a calibrated reference image (underlay) to an OpenAI-compatible chat-completions
## endpoint on this machine (Ollama or LM Studio both expose /v1/chat/completions) and turns
## the returned wall / opening JSON into PREVIEW entities. Nothing is added to the project
## until the user confirms with apply_preview().
##
## Coordinate convention in the prompt: the model returns normalized image coordinates
## u, v in [0, 1] (u from the left edge, v from the top edge). They are mapped to plan metres
## through the underlay record: world = position + (u * size.x, v * size.y) rotated by rotation
## about position (same convention as HWPlanUnderlay). Housewright walls are orthogonal, so a
## traced wall is snapped to the nearest horizontal or vertical axis (a diagonal wall becomes
## the axis with the larger span), then to the 0.05 m plan grid. Walls shorter than 0.25 m
## after snapping are skipped with a warning. Openings are attached to the nearest traced wall.
##
## API:
##   normalize_endpoint(url)                          -> URL ending in /chat/completions
##   build_prompts(underlay, project)                 -> {system, user}
##   build_payload(opts, project, underlay)           -> {ok, error, payload, endpoint, model, image_path}
##   extract_response_content(parsed_json)            -> {ok, content, error}  (OpenAI + Ollama shapes)
##   extract_json(content)                            -> {ok, error, data}
##   parse_response(content, project, underlay, opts) -> {ok, error, walls, openings, warnings}
##   trace(image_path, settings, project, underlay)   -> async; full round-trip (HTTPRequest)
##   apply_preview(preview, opts)                     -> {ok, error, walls_applied, openings_applied, ...}
##
## apply_preview uses the shared command layer: each wall is tried through
## AppState.dispatch_command("upsert_wall", ...) first. A new closed loop of walls cannot pass
## the one-wall-at-a-time joint validation, so when the per-wall path fails (or when there are
## several walls) any walls added so far are rolled back with undo() and all walls are added in
## ONE atomic commit through AppState.commit_project() (still the same undo stack). Openings
## are then placed with dispatch_command("place_opening", ...). Anything that still fails is
## reported in `errors`; nothing is half-applied silently.

const Schema = preload("res://src/core/schema.gd")
const Geometry = preload("res://src/core/geometry.gd")

const DEFAULT_OLLAMA_URL := "http://127.0.0.1:11434/v1/chat/completions"
const DEFAULT_OLLAMA_MODEL := "qwen2.5vl:7b"
const DEFAULT_LMSTUDIO_URL := "http://127.0.0.1:1234/v1/chat/completions"
const DEFAULT_LMSTUDIO_MODEL := "qwen2-vl-7b-instruct"
const DEFAULT_TIMEOUT_SEC := 90.0
const GRID_STEP := 0.05
const MAX_WALLS := 200
const MAX_OPENINGS := 200
const MIN_WALL_LEN := 0.25
const MAX_OPENING_SNAP_DIST := 1.5
const DEFAULT_WALL_THICKNESS := 0.12
const MIN_WALL_THICKNESS := 0.05
const MAX_WALL_THICKNESS := 0.5
const OPENING_KINDS := ["door", "window", "slider", "opening"]
const SUPPORTED_IMAGE_MIMES := {"png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg", "webp": "image/webp"}


# ---------------------------------------------------------------------------
# Endpoint and payload
# ---------------------------------------------------------------------------

static func normalize_endpoint(url: String) -> String:
	## Accepts "http://127.0.0.1:11434", ".../v1" or a full ".../v1/chat/completions" URL.
	var u := url.strip_edges()
	if u == "":
		return ""
	while u.ends_with("/"):
		u = u.substr(0, u.length() - 1)
	var low := u.to_lower()
	if low.ends_with("/chat/completions"):
		return u
	if low.ends_with("/api/chat"):
		return u.substr(0, u.length() - "/api/chat".length()) + "/v1/chat/completions"
	if low.ends_with("/v1"):
		return u + "/chat/completions"
	var scheme_end := u.find("://")
	if scheme_end >= 0:
		var after := u.substr(scheme_end + 3)
		if after.find("/") < 0:
			return u + "/v1/chat/completions"
	return u + "/v1/chat/completions"


static func _abs_path(path: String) -> String:
	var p := path.strip_edges()
	if p == "":
		return ""
	if p.begins_with("user://") or p.begins_with("res://"):
		return ProjectSettings.globalize_path(p)
	return p


static func build_prompts(underlay: Dictionary, _project: Dictionary) -> Dictionary:
	var pos: Array = underlay.get("position", [0.0, 0.0])
	var size: Array = underlay.get("size", [12.0, 8.0])
	var rot := float(underlay.get("rotation", 0.0))
	var system := "You are an architectural plan tracing assistant. You read a floor-plan reference image and return STRICT JSON only — no prose and no markdown fences. Coordinates are normalized image coordinates u, v in [0, 1]: u = horizontal fraction from the left edge (0..1), v = vertical fraction from the top edge (0..1)."
	var user := ""
	user += "Trace the floor plan in this image.\n"
	user += "Image placement on the Housewright plan (metres; x = east, z = south): top-left corner at [%.2f, %.2f], the image spans %.2f m wide and %.2f m deep" % [float(pos[0]), float(pos[1]), float(size[0]), float(size[1])]
	if absf(rot) > 0.0001:
		user += ", rotated %.3f rad clockwise on the plan" % rot
	user += ".\n"
	user += "Return ONE JSON object with exactly these keys:\n"
	user += "{\"walls\": [{\"a\": [u, v], \"b\": [u, v], \"thickness\": 0.12, \"kind\": \"interior\"}], \"openings\": [{\"kind\": \"door\", \"center\": [u, v], \"width\": 0.9, \"height\": 2.05, \"sill\": 0.0}]}\n"
	user += "Rules: only straight walls that follow the drawn plan; \"kind\" is \"exterior\" or \"interior\"; wall thickess in metres (0.05 to 0.5); openings are \"door\" or \"window\", centered on a wall, width and height in metres (door width 0.6 to 2.4, window width 0.3 to 4.0, door height about 2.05, window height about 1.2); skip furniture, dimension text and notes; if the image shows no plan walls return {\"walls\": [], \"openings\": []}."
	return {"system": system, "user": user}


static func build_payload(opts: Dictionary, project: Dictionary, underlay: Dictionary) -> Dictionary:
	## Builds the OpenAI-compatible chat-completions request body with the reference image inline.
	var out: Dictionary = {"ok": false, "error": "", "payload": {}, "endpoint": "", "model": "", "image_path": ""}
	var endpoint := normalize_endpoint(str(opts.get("endpoint", "")))
	if endpoint == "":
		out["error"] = "Enter the vision endpoint URL (for example %s)." % DEFAULT_OLLAMA_URL
		return out
	if not (endpoint.begins_with("http://") or endpoint.begins_with("https://")):
		out["error"] = "The endpoint must start with http:// or https://."
		return out
	if not (underlay is Dictionary) or not underlay.has("position") or not underlay.has("size"):
		out["error"] = "Pick a reference image with a position and size on the plan before tracing."
		return out
	var image_path := str(opts.get("image_path", "")).strip_edges()
	if image_path == "":
		image_path = str(underlay.get("path", "")).strip_edges()
	var abs_path := _abs_path(image_path)
	if abs_path == "" or not FileAccess.file_exists(abs_path):
		out["error"] = "Reference image not found: %s." % (image_path if image_path != "" else "(no path)")
		return out
	var ext := abs_path.get_extension().to_lower()
	if not SUPPORTED_IMAGE_MIMES.has(ext):
		out["error"] = "Only PNG, JPG and WebP reference images can be traced (got .%s)." % ext
		return out
	var bytes := FileAccess.get_file_as_bytes(abs_path)
	if bytes.is_empty():
		out["error"] = "The reference image is empty or could not be read."
		return out
	var mime := str(SUPPORTED_IMAGE_MIMES[ext])
	var b64 := Marshalls.raw_to_base64(bytes)
	var prompts := build_prompts(underlay, project)
	var model := str(opts.get("model", "")).strip_edges()
	if model == "":
		model = DEFAULT_OLLAMA_MODEL
	var payload: Dictionary = {
		"model": model,
		"messages": [
			{"role": "system", "content": prompts["system"]},
			{"role": "user", "content": [
				{"type": "text", "text": prompts["user"]},
				{"type": "image_url", "image_url": {"url": "data:%s;base64,%s" % [mime, b64]}},
			]},
		],
		"temperature": 0,
		"stream": false,
	}
	out["ok"] = true
	out["payload"] = payload
	out["endpoint"] = endpoint
	out["model"] = model
	out["image_path"] = image_path
	return out


# ---------------------------------------------------------------------------
# Response parsing
# ---------------------------------------------------------------------------

static func extract_response_content(body_json: Variant) -> Dictionary:
	## Reads the assistant text from an OpenAI-compatible or Ollama chat response.
	if body_json is Dictionary:
		var d: Dictionary = body_json
		if d.has("error") and d["error"] != null:
			var er = d["error"]
			if er is Dictionary:
				return {"ok": false, "content": "", "error": str((er as Dictionary).get("message", JSON.stringify(er)))}
			return {"ok": false, "content": "", "error": str(er)}
		if d.has("choices") and d["choices"] is Array and not (d["choices"] as Array).is_empty():
			var choices: Array = d["choices"]
			var choice0 = choices[0]
			if choice0 is Dictionary:
				var ch: Dictionary = choice0
				var msg = ch.get("message", {})
				if msg is Dictionary:
					var content = (msg as Dictionary).get("content", "")
					if content is String:
						return {"ok": true, "content": str(content), "error": ""}
					if content is Array:
						var parts: PackedStringArray = PackedStringArray()
						for part in (content as Array):
							if part is Dictionary:
								var pd: Dictionary = part
								if str(pd.get("type", "text")) == "text" or not pd.has("type"):
									parts.append(str(pd.get("text", "")))
						return {"ok": true, "content": "\n".join(parts), "error": ""}
				if ch.has("text"):
					return {"ok": true, "content": str(ch["text"]), "error": ""}
		if d.has("message") and d["message"] is Dictionary and (d["message"] as Dictionary).has("content"):
			return {"ok": true, "content": str((d["message"] as Dictionary)["content"]), "error": ""}
		if d.has("response"):
			return {"ok": true, "content": str(d["response"]), "error": ""}
	return {"ok": false, "content": "", "error": "The endpoint returned an unexpected response (no chat message content)."}


static func extract_json(content: String) -> Dictionary:
	## Finds the first balanced JSON object in the model text (handles code fences and prose).
	var text := content
	if text.strip_edges() == "":
		return {"ok": false, "error": "The model returned an empty response.", "data": {}}
	var i := text.find("{")
	while i >= 0 and i < text.length():
		var depth := 0
		var in_str := false
		var escaped := false
		var j := i
		var found := false
		while j < text.length():
			var c := text[j]
			if in_str:
				if escaped:
					escaped = false
				elif c == "\\":
					escaped = true
				elif c == "\"":
					in_str = false
			else:
				if c == "\"":
					in_str = true
				elif c == "{":
					depth += 1
				elif c == "}":
					depth -= 1
					if depth == 0:
						found = true
						break
			j += 1
		if found:
			var parser := JSON.new()
			if parser.parse(text.substr(i, j - i + 1)) == OK and parser.data is Dictionary:
				return {"ok": true, "error": "", "data": parser.data}
		i = text.find("{", i + 1)
	return {"ok": false, "error": "The model response did not contain a valid JSON object.", "data": {}}


static func _uv_pair(v: Variant) -> Variant:
	## Returns Vector2(u, v) for a two-number array, or null when the value is not usable.
	if not (v is Array) or (v as Array).size() < 2:
		return null
	var arr: Array = v
	var x = arr[0]
	var y = arr[1]
	if not ((x is int or x is float) and (y is int or y is float)):
		return null
	return Vector2(float(x), float(y))


static func _uv_in_range(uv: Vector2) -> bool:
	return uv.x >= -0.02 and uv.x <= 1.02 and uv.y >= -0.02 and uv.y <= 1.02


static func _uv_to_world(uv: Vector2, pos: Vector2, size: Vector2, rot: float) -> Vector2:
	var clamped := Vector2(clampf(uv.x, 0.0, 1.0), clampf(uv.y, 0.0, 1.0))
	return pos + (Vector2(clamped.x * size.x, clamped.y * size.y)).rotated(rot)


static func _clean(v: float) -> float:
	## Removes float32 noise from Vector2 components before writing plan values.
	return roundf(v * 1000.0) / 1000.0


static func _unique_preview_id(project: Dictionary, collection: String, base: String) -> String:
	var taken: Dictionary = {}
	for it in project.get(collection, []):
		if it is Dictionary:
			taken[str((it as Dictionary).get("id", ""))] = true
	var candidate := base
	var n := 2
	while taken.has(candidate):
		candidate = "%s-%d" % [base, n]
		n += 1
	return candidate


static func parse_response(content: String, project: Dictionary, underlay: Dictionary, opts: Dictionary = {}) -> Dictionary:
	## Converts model text into preview walls and openings in plan metres. Does not edit anything.
	var out: Dictionary = {"ok": false, "error": "", "walls": [], "openings": [], "warnings": []}
	var warnings: Array = []
	var extracted := extract_json(content)
	if not bool(extracted.get("ok", false)):
		out["error"] = str(extracted.get("error", "The model response was not valid JSON."))
		return out
	var data: Dictionary = extracted["data"]
	if not (data.has("walls") or data.has("openings")):
		out["error"] = "The model JSON has no \"walls\" or \"openings\" keys."
		return out
	var pos := Vector2.ZERO
	var size := Vector2.ZERO
	var rot := 0.0
	if underlay is Dictionary and underlay.has("position") and underlay.has("size"):
		var pr = underlay["position"]
		var sr = underlay["size"]
		if pr is Array and (pr as Array).size() >= 2 and sr is Array and (sr as Array).size() >= 2:
			pos = Vector2(float(pr[0]), float(pr[1]))
			size = Vector2(float(sr[0]), float(sr[1]))
			rot = float(underlay.get("rotation", 0.0))
	if size.x <= 0.01 or size.y <= 0.01:
		out["error"] = "The reference image needs a position and size on the plan before it can be traced."
		return out
	var lid := ""
	if opts is Dictionary:
		lid = str(opts.get("level_id", "")).strip_edges()
	if lid == "":
		lid = str(Schema.first_level_id(project))
	var level: Dictionary = Schema.level_by_id(project, lid)
	var ceiling := Schema.level_ceiling_m(level) if not level.is_empty() else 2.7
	var walls: Array = []
	var segments: Array = []
	var seen_walls: Dictionary = {}

	# --- Walls.
	var raw_walls = data.get("walls", [])
	if raw_walls is Array:
		for wv in (raw_walls as Array):
			if walls.size() >= MAX_WALLS:
				warnings.append("Stopped after %d walls." % MAX_WALLS)
				break
			if not (wv is Dictionary):
				continue
			var wd: Dictionary = wv
			var auv = _uv_pair(wd.get("a", wd.get("a_uv", null)))
			var buv = _uv_pair(wd.get("b", wd.get("b_uv", null)))
			if auv == null or buv == null:
				warnings.append("Skipped a wall with missing endpoint coordinates.")
				continue
			var uva: Vector2 = auv
			var uvb: Vector2 = buv
			if not _uv_in_range(uva) or not _uv_in_range(uvb):
				warnings.append("Skipped a wall whose endpoints fall outside the image.")
				continue
			var wa0 := _uv_to_world(uva, pos, size, rot)
			var wb0 := _uv_to_world(uvb, pos, size, rot)
			# Housewright walls are orthogonal: snap to the dominant axis.
			var d := wb0 - wa0
			var wa := wa0
			var wb := wb0
			if absf(d.x) >= absf(d.y):
				wb = Vector2(wb0.x, wa.y)
			else:
				wb = Vector2(wa.x, wb0.y)
			wa = Vector2(snappedf(wa.x, GRID_STEP), snappedf(wa.y, GRID_STEP))
			wb = Vector2(snappedf(wb.x, GRID_STEP), snappedf(wb.y, GRID_STEP))
			if wa.distance_to(wb) < MIN_WALL_LEN:
				warnings.append("Skipped a wall shorter than %.2f m after snapping." % MIN_WALL_LEN)
				continue
			var key_a := "%.3f,%.3f" % [wa.x, wa.y]
			var key_b := "%.3f,%.3f" % [wb.x, wb.y]
			var key := key_a + "|" + key_b if key_a < key_b else key_b + "|" + key_a
			if seen_walls.has(key):
				warnings.append("Skipped a duplicate wall.")
				continue
			seen_walls[key] = true
			var thickness := DEFAULT_WALL_THICKNESS
			if wd.has("thickness"):
				var tv = wd["thickness"]
				if tv is int or tv is float:
					thickness = clampf(float(tv), MIN_WALL_THICKNESS, MAX_WALL_THICKNESS)
			thickness = snappedf(thickness, 0.01)
			var kind := "exterior" if str(wd.get("kind", "")).strip_edges().to_lower() == "exterior" else "interior"
			var wid := _unique_preview_id(project, "walls", "ai-wall-%d" % (walls.size() + 1))
			var wall: Dictionary = {
				"id": wid,
				"name": "Traced wall %d" % (walls.size() + 1),
				"a": [_clean(wa.x), _clean(wa.y)],
				"b": [_clean(wb.x), _clean(wb.y)],
				"thickness": thickness,
				"height": snappedf(ceiling, 0.01),
				"kind": kind,
				"levelId": lid,
				"entityType": "Wall",
			}
			walls.append(wall)
			segments.append({"a": wa, "b": wb, "id": wid, "len": wa.distance_to(wb), "height": float(wall["height"])})

	# --- Openings.
	var openings: Array = []
	var raw_openings = data.get("openings", [])
	if raw_openings is Array:
		for ov in (raw_openings as Array):
			if openings.size() >= MAX_OPENINGS:
				warnings.append("Stopped after %d openings." % MAX_OPENINGS)
				break
			if not (ov is Dictionary):
				continue
			var od: Dictionary = ov
			var kind_raw := str(od.get("kind", "window")).strip_edges().to_lower()
			var kind := kind_raw
			if not OPENING_KINDS.has(kind):
				kind = "window"
				warnings.append("Unknown opening kind \"%s\" treated as a window." % kind_raw)
			var cuv = _uv_pair(od.get("center", od.get("position", null)))
			if cuv == null:
				warnings.append("Skipped an opening with no centre point.")
				continue
			var uv: Vector2 = cuv
			if not _uv_in_range(uv):
				warnings.append("Skipped an opening outside the image.")
				continue
			if segments.is_empty():
				warnings.append("Skipped an opening because no walls were traced.")
				continue
			var cw := _uv_to_world(uv, pos, size, rot)
			var best_i := -1
			var best_d := INF
			var best_off := 0.0
			for si in segments.size():
				var seg: Dictionary = segments[si]
				var sa: Vector2 = seg["a"]
				var sb: Vector2 = seg["b"]
				var ab := sb - sa
				var l2 := ab.length_squared()
				if l2 < 0.000001:
					continue
				var t := clampf((cw - sa).dot(ab) / l2, 0.0, 1.0)
				var q := sa + ab * t
				var dist := cw.distance_to(q)
				if dist < best_d:
					best_d = dist
					best_i = si
					best_off = t * float(seg["len"])
			if best_i < 0 or best_d > MAX_OPENING_SNAP_DIST:
				warnings.append("Skipped an opening that is not on a traced wall.")
				continue
			var seg_sel: Dictionary = segments[best_i]
			var wall_len := float(seg_sel["len"])
			var default_w := 0.9 if kind == "door" else (2.0 if kind == "slider" else 1.2)
			var default_h := 2.05 if kind in ["door", "opening"] else (2.1 if kind == "slider" else 1.2)
			var default_sill := 0.0 if kind in ["door", "opening", "slider"] else 0.9
			var width := default_w
			if od.has("width") and (od["width"] is int or od["width"] is float):
				width = float(od["width"])
			var min_w := Geometry.MIN_END_CLEARANCE + 0.05
			if kind == "door":
				min_w = 0.6
			elif kind != "window":
				min_w = 0.3
			else:
				min_w = 0.3
			width = clampf(width, min_w, 6.0)
			width = snappedf(width, 0.01)
			if width > wall_len - 2.0 * Geometry.MIN_END_CLEARANCE - 0.02:
				var shrunk := snappedf(floor((wall_len - 2.0 * Geometry.MIN_END_CLEARANCE - 0.05) * 100.0) / 100.0, 0.01)
				if shrunk < min_w:
					warnings.append("Skipped an opening wider than its wall.")
					continue
				width = shrunk
				warnings.append("Narrowed an opening to fit its wall (%.2f m)." % width)
			var height := default_h
			if od.has("height") and (od["height"] is int or od["height"] is float):
				height = float(od["height"])
			var sill := default_sill
			if od.has("sill") and (od["sill"] is int or od["sill"] is float):
				sill = float(od["sill"])
			height = clampf(height, 0.3, 4.0)
			sill = clampf(sill, 0.0, 3.0)
			var wall_h := float(seg_sel["height"])
			if sill + height > wall_h - 0.02:
				sill = clampf(wall_h - height - 0.02, 0.0, 3.0)
			if sill + height > wall_h + 0.02:
				height = maxf(0.25, wall_h - sill - 0.02)
				warnings.append("Reduced an opening height to fit under the ceiling.")
			if sill + height > wall_h + 0.02 or height < 0.25:
				warnings.append("Skipped an opening that does not fit its wall height.")
				continue
			var half := width * 0.5
			var min_off := half + Geometry.MIN_END_CLEARANCE
			var max_off := wall_len - half - Geometry.MIN_END_CLEARANCE
			var off := clampf(best_off, min_off, max(0.0, max_off))
			if absf(off - best_off) > 0.015:
				warnings.append("Moved an opening clear of the wall end.")
			var oid := _unique_preview_id(project, "openings", "ai-opening-%d" % (openings.size() + 1))
			openings.append({
				"id": oid,
				"wallId": str(seg_sel["id"]),
				"kind": kind,
				"offset": snappedf(off, 0.01),
				"width": width,
				"height": snappedf(height, 0.01),
				"sill": snappedf(sill, 0.01),
				"label": "Traced %s %d" % [kind.capitalize(), openings.size() + 1],
			})

	out["warnings"] = warnings
	if walls.is_empty() and openings.is_empty():
		out["error"] = "No usable walls or openings were found in the model response."
		return out
	out["walls"] = walls
	out["openings"] = openings
	out["ok"] = true
	return out


# ---------------------------------------------------------------------------
# Network round-trip (local endpoint)
# ---------------------------------------------------------------------------

static func trace(image_path: String, settings: Dictionary, project: Dictionary, underlay: Dictionary) -> Dictionary:
	## Async. Sends the reference image to the configured local vision endpoint and returns a
	## preview. Returns {ok: false, error} on any connection, HTTP or parsing failure.
	var out: Dictionary = {"ok": false, "error": "", "walls": [], "openings": [], "warnings": [], "raw_content": "", "endpoint": "", "model": ""}
	var opts: Dictionary = {
		"endpoint": str(settings.get("endpoint", "")),
		"model": str(settings.get("model", "")),
		"api_key": str(settings.get("api_key", "")),
		"image_path": image_path,
	}
	var built := build_payload(opts, project, underlay)
	if not bool(built.get("ok", false)):
		out["error"] = str(built.get("error", "The trace request could not be built."))
		return out
	var endpoint := str(built["endpoint"])
	out["endpoint"] = endpoint
	out["model"] = str(built["model"])
	var ml := Engine.get_main_loop()
	if not (ml is SceneTree):
		out["error"] = "The trace needs a running scene tree."
		return out
	var tree: SceneTree = ml
	var req := HTTPRequest.new()
	var timeout := DEFAULT_TIMEOUT_SEC
	if settings is Dictionary and settings.has("timeout_sec") and (settings["timeout_sec"] is int or settings["timeout_sec"] is float):
		timeout = float(settings["timeout_sec"])
	req.set("timeout", maxf(5.0, timeout))
	tree.root.add_child(req)
	var headers: PackedStringArray = PackedStringArray(["Content-Type: application/json", "Accept: application/json"])
	var key := str(opts["api_key"]).strip_edges()
	if key != "":
		headers.append("Authorization: Bearer %s" % key)
	var err: int = req.request(endpoint, headers, HTTPClient.METHOD_POST, JSON.stringify(built["payload"]))
	if err != OK:
		req.queue_free()
		out["error"] = "Could not start the request to %s (error %d)." % [endpoint, err]
		return out
	var res: Array = await req.request_completed
	req.queue_free()
	var result := int(res[0])
	var code := int(res[1])
	var body_bytes: PackedByteArray = res[3]
	if result != HTTPRequest.RESULT_SUCCESS:
		var reasons: Dictionary = {
			HTTPRequest.RESULT_CANT_CONNECT: "could not connect",
			HTTPRequest.RESULT_CANT_RESOLVE: "could not resolve the host",
			HTTPRequest.RESULT_CONNECTION_ERROR: "had a connection error",
			HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR: "failed the TLS handshake",
			HTTPRequest.RESULT_NO_RESPONSE: "returned no response",
			HTTPRequest.RESULT_TIMEOUT: "timed out",
		}
		out["error"] = "The AI endpoint at %s %s. Is Ollama or LM Studio running at that address?" % [endpoint, str(reasons.get(result, "failed (result %d)" % result))]
		return out
	var body_text := body_bytes.get_string_from_utf8()
	if code < 200 or code >= 300:
		var msg := ""
		var parsed_body = JSON.parse_string(body_text)
		if parsed_body is Dictionary and (parsed_body as Dictionary).has("error"):
			var er = (parsed_body as Dictionary)["error"]
			msg = str((er as Dictionary).get("message", "")) if er is Dictionary else str(er)
		out["error"] = "The AI endpoint returned HTTP %d%s" % [code, (": " + msg) if msg != "" else "."]
		return out
	var body_json = JSON.parse_string(body_text)
	var ex := extract_response_content(body_json)
	if not bool(ex.get("ok", false)):
		out["error"] = str(ex.get("error", "The endpoint returned an unexpected response."))
		return out
	var content := str(ex.get("content", ""))
	var parsed := parse_response(content, project, underlay, {})
	for k in parsed:
		out[k] = parsed[k]
	out["raw_content"] = content
	out["endpoint"] = endpoint
	out["model"] = str(built["model"])
	return out


# ---------------------------------------------------------------------------
# Applying the confirmed preview
# ---------------------------------------------------------------------------

static func _app(app: Node = null) -> Node:
	if app != null and is_instance_valid(app) and app.has_method("dispatch_command"):
		return app
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		var tree: SceneTree = ml
		var node: Node = tree.root.get_node_or_null("AppState")
		if node != null and node.has_method("dispatch_command"):
			return node
	return null


static func apply_preview(preview: Dictionary, opts: Dictionary = {}) -> Dictionary:
	## Commits a confirmed preview. Walls are added first (one dispatch_command each when that
	## works, otherwise all together in one atomic commit_project after rolling back), then the
	## openings are placed on the new walls with dispatch_command("place_opening", ...).
	var out: Dictionary = {
		"ok": false, "error": "", "walls_applied": 0, "openings_applied": 0,
		"wall_ids": {}, "opening_ids": [], "errors": [], "warnings": [], "mode": "",
	}
	var app := _app(opts.get("app", null) if opts is Dictionary else null)
	if app == null:
		out["error"] = "The Housewright app state is not available."
		return out
	var raw_walls = preview.get("walls", [])
	var raw_openings = preview.get("openings", [])
	var walls_in: Array = raw_walls if raw_walls is Array else []
	var openings_in: Array = raw_openings if raw_openings is Array else []
	if walls_in.is_empty() and openings_in.is_empty():
		out["error"] = "The preview has nothing to apply."
		return out
	var raw_project = app.get("project")
	var project: Dictionary = raw_project if raw_project is Dictionary else {}
	var errors: Array = []

	# --- Resolve unique IDs for the preview walls (and keep openings pointing at them).
	var wall_map: Dictionary = {}
	var walls_out: Array = []
	var taken_ids: Dictionary = {}
	for wv in walls_in:
		if not (wv is Dictionary):
			continue
		var w: Dictionary = (wv as Dictionary).duplicate(true)
		var pid := str(w.get("id", "ai-wall-%d" % (walls_out.size() + 1)))
		var rid := pid
		var n := 2
		while taken_ids.has(rid) or not Geometry.find_wall(project, rid).is_empty():
			rid = "%s-%d" % [pid, n]
			n += 1
		taken_ids[rid] = true
		w["id"] = rid
		wall_map[pid] = rid
		walls_out.append(w)
	var openings_out: Array = []
	for ov in openings_in:
		if not (ov is Dictionary):
			continue
		var o: Dictionary = (ov as Dictionary).duplicate(true)
		var old_wall := str(o.get("wallId", ""))
		if wall_map.has(old_wall):
			o["wallId"] = str(wall_map[old_wall])
		openings_out.append(o)

	# --- Walls.
	if not walls_out.is_empty():
		var applied := 0
		var seq_ok := true
		for wv in walls_out:
			var w: Dictionary = wv
			var args: Dictionary = {
				"id": str(w["id"]),
				"name": str(w.get("name", "Traced wall")),
				"a": w.get("a"),
				"b": w.get("b"),
				"thickness": float(w.get("thickness", DEFAULT_WALL_THICKNESS)),
				"height": float(w.get("height", 2.7)),
				"kind": str(w.get("kind", "interior")),
				"levelId": str(w.get("levelId", "")),
			}
			var res = app.call("dispatch_command", "upsert_wall", args)
			if res is Dictionary and bool((res as Dictionary).get("ok", false)):
				applied += 1
			else:
				seq_ok = false
				var msg := "A wall was rejected."
				if res is Dictionary:
					msg = str((res as Dictionary).get("error", msg))
				errors.append(msg)
				break
		if seq_ok:
			out["walls_applied"] = applied
			out["mode"] = "sequential"
			out["wall_ids"] = wall_map
		else:
			# Roll back the walls that went in through dispatch_command (if any), then add all
			# walls in one validated commit so a traced loop or bay is applied or refused whole.
			for _i in applied:
				app.call("undo")
			errors.clear()
			var raw_now = app.get("project")
			var base: Dictionary = raw_now.duplicate(true) if raw_now is Dictionary else project.duplicate(true)
			for wv in walls_out:
				var w: Dictionary = wv
				var wall: Dictionary = {
					"id": str(w["id"]),
					"name": str(w.get("name", "Traced wall")),
					"a": w.get("a"),
					"b": w.get("b"),
					"thickness": float(w.get("thickness", DEFAULT_WALL_THICKNESS)),
					"height": float(w.get("height", 2.7)),
					"kind": str(w.get("kind", "interior")),
					"exteriorMaterial": "plaster",
					"interiorMaterial": "plaster",
					"levelId": str(w.get("levelId", "")),
					"entityType": "Wall",
				}
				var arr: Array = base.get("walls", [])
				arr.append(wall)
				base["walls"] = arr
			var commit = app.call("commit_project", base, "Apply AI trace (walls)", {"wall": wall_map.values()})
			if commit is Dictionary and bool((commit as Dictionary).get("ok", false)):
				out["walls_applied"] = walls_out.size()
				out["mode"] = "atomic"
				out["wall_ids"] = wall_map
			else:
				out["mode"] = "atomic"
				if commit is Dictionary:
					var errs: Array = (commit as Dictionary).get("errors", [])
					if errs is Array and not errs.is_empty():
						for ev in (errs as Array):
							if ev is Dictionary:
								errors.append(str((ev as Dictionary).get("message", "A wall was rejected.")))
							else:
								errors.append(str(ev))
					elif (commit as Dictionary).has("error"):
						errors.append(str((commit as Dictionary)["error"]))
				if errors.is_empty():
					errors.append("The traced walls were rejected by project validation.")
				out["errors"] = errors
				out["error"] = str(errors[0]) if not errors.is_empty() else "The traced walls were rejected."
				return out

	# --- Openings (placed on the committed walls through the shared command layer).
	for ov in openings_out:
		var o: Dictionary = ov
		var oargs: Dictionary = {
			"wallId": str(o.get("wallId", "")),
			"kind": str(o.get("kind", "window")),
			"offset": float(o.get("offset", 0.0)),
			"width": float(o.get("width", 0.9)),
			"height": float(o.get("height", 2.05)),
			"sill": float(o.get("sill", 0.0)),
			"label": str(o.get("label", "Traced opening")),
		}
		var ores = app.call("dispatch_command", "place_opening", oargs)
		if ores is Dictionary and bool((ores as Dictionary).get("ok", false)):
			var detail = (ores as Dictionary).get("detail", {})
			var new_id := str((detail as Dictionary).get("id", "")) if detail is Dictionary else ""
			var ids: Array = out["opening_ids"]
			ids.append(new_id)
			out["opening_ids"] = ids
			out["openings_applied"] = int(out["openings_applied"]) + 1
		else:
			var omsg := "An opening was rejected."
			if ores is Dictionary:
				omsg = str((ores as Dictionary).get("error", omsg))
			errors.append("%s (%s)" % [omsg, str(o.get("label", "opening"))])

	out["errors"] = errors
	out["ok"] = int(out["walls_applied"]) > 0 or int(out["openings_applied"]) > 0
	if not bool(out["ok"]):
		out["error"] = str(errors[0]) if not errors.is_empty() else "Nothing could be applied."
	elif not errors.is_empty():
		out["error"] = str(errors[0])
	return out
