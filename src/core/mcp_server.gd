extends RefCounted
class_name HWMCPPServer
## Localhost-only HTTP + JSON-RPC 2.0 / MCP-compatible tool server for Housewright.
##
## The server binds to 127.0.0.1 only and never starts by itself: the user turns it on from the
## top bar menu ("AI & MCP  ·  MCP server"). It exposes deterministic project operations that
## reuse the app's single command layer, so MCP edits and UI edits share one undo stack:
##   - AppState.dispatch_command(op, args) for every mutation (add_level, upsert_wall,
##     place_opening, place_stair, place_mep)
##   - AppState.undo() / AppState.redo()
##   - HWMCPPServer.resolve_app() looks up the AppState autoload at runtime (no compile-time
##     autoload identifier), so the tool handlers also work from headless `-s` probes.
##
## HTTP surface (all paths accepted, `POST /` and `POST /mcp` recommended):
##   GET  /            -> service description JSON
##   GET  /health      -> {"status": "ok", ...}
##   POST /            -> JSON-RPC 2.0 message (MCP Streamable-HTTP style request/response)
##   OPTIONS *         -> 204 with CORS headers
## JSON-RPC methods: initialize, notifications/initialized (and any notifications/* -> 202),
##   ping, tools/list, tools/call.
## MCP tools (12): get_project_state, add_level, upsert_wall, place_opening, place_stair,
##   place_mep, run_irc_validation, run_clash_detection, get_bom_takeoff, capture_view, undo, redo.
##
## Socket lifecycle: `start(port)`, `poll()` once per frame (accept, read, respond, close),
## `stop()`, `is_running()`, `port()`, `last_error()`. Requests are small (max 1 MiB body) and
## idle connections are dropped after 5 s.
##
## capture_view renders the live 3D viewport and therefore needs frames to pass. Over HTTP the
## server handles it asynchronously; for direct calls use `handle_jsonrpc_async()` (await) or
## the pure synchronous `handle_jsonrpc()`, which answers capture_view with a clear error when
## no live view is available.

const DEFAULT_PORT := 8765
const BIND_HOST := "127.0.0.1"
const MAX_BODY_BYTES := 1048576
const MAX_REQUEST_BYTES := 1048576 + 16384
const MAX_CONNECTIONS := 16
const REQUEST_TIMEOUT_MS := 5000
const LINGER_MS := 40
const PROTOCOL_VERSION := "2025-03-26"
const SERVER_NAME := "housewright"
const SERVER_VERSION := "0.1.0"

const Schema = preload("res://src/core/schema.gd")
const Geometry = preload("res://src/core/geometry.gd")
const IRCValidator = preload("res://src/core/irc_validator.gd")
const ClashDetector = preload("res://src/core/clash_detector.gd")
const Takeoff = preload("res://src/core/takeoff.gd")

const STATUS_TEXT := {
	200: "OK",
	202: "Accepted",
	204: "No Content",
	400: "Bad Request",
	404: "Not Found",
	405: "Method Not Allowed",
	413: "Payload Too Large",
	500: "Internal Server Error",
}

const METHOD_NOT_FOUND := -32601
const PARSE_ERROR := -32700
const INVALID_REQUEST := -32600
const INVALID_PARAMS := -32602
const INTERNAL_ERROR := -32603

## Optional explicit AppState node (probes can pass a store instance); null uses the autoload.
var app_override: Node = null

var _server: TCPServer = null
var _running: bool = false
var _port: int = 0
var _last_error: String = ""
var _conns: Array = []


# ---------------------------------------------------------------------------
# Socket server lifecycle
# ---------------------------------------------------------------------------

func start(port: int = DEFAULT_PORT) -> Dictionary:
	if _running:
		stop()
	if port < 1024 or port > 65535:
		_last_error = "Port must be between 1024 and 65535."
		return {"ok": false, "error": _last_error}
	var srv := TCPServer.new()
	var err: int = srv.listen(port, BIND_HOST)
	if err != OK:
		_last_error = "Could not listen on %s:%d (error %d). The port may be in use." % [BIND_HOST, port, err]
		return {"ok": false, "error": _last_error}
	_server = srv
	_port = port
	_running = true
	_last_error = ""
	return {"ok": true, "host": BIND_HOST, "port": port, "url": "http://%s:%d/mcp" % [BIND_HOST, port]}


func stop() -> void:
	for c_v in _conns:
		var conn: Dictionary = c_v
		var peer = conn.get("peer", null)
		if peer != null:
			(peer as StreamPeerTCP).disconnect_from_host()
	_conns.clear()
	if _server != null:
		_server.stop()
	_server = null
	_running = false
	_port = 0


func is_running() -> bool:
	return _running


func port() -> int:
	return _port


func last_error() -> String:
	return _last_error


func poll() -> void:
	## Accepts connections and advances every open request. Call once per frame.
	if not _running or _server == null:
		return
	var now := Time.get_ticks_msec()
	var accepted := 0
	while _server.is_connection_available() and accepted < 8:
		var new_peer: StreamPeerTCP = _server.take_connection()
		if new_peer == null:
			break
		if _conns.size() >= MAX_CONNECTIONS:
			new_peer.disconnect_from_host()
			continue
		new_peer.set_no_delay(true)
		_conns.append({
			"peer": new_peer,
			"buf": PackedByteArray(),
			"created": now,
			"header_done": false,
			"header_end": 0,
			"content_length": 0,
			"method": "",
			"path": "",
			"dispatched": false,
			"sent": false,
			"close_at": 0,
		})
		accepted += 1
	var keep: Array = []
	for c_v in _conns:
		var conn: Dictionary = c_v
		if _poll_conn(conn, now):
			keep.append(conn)
	_conns = keep


func _poll_conn(conn: Dictionary, now: int) -> bool:
	var peer: StreamPeerTCP = conn["peer"]
	peer.poll()
	var st := peer.get_status()
	if st == StreamPeerTCP.STATUS_CONNECTED:
		if not bool(conn["sent"]):
			var avail := peer.get_available_bytes()
			if avail > 0:
				var part: Array = peer.get_partial_data(mini(avail, 65536))
				if int(part[0]) == OK:
					var buf: PackedByteArray = conn["buf"]
					buf.append_array(part[1])
					conn["buf"] = buf
			var cur: PackedByteArray = conn["buf"]
			if cur.size() > MAX_REQUEST_BYTES:
				_write(conn, encode_http(http_response(413, "{\"error\":\"Request too large.\"}")))
				return true
			if not bool(conn["header_done"]):
				var h_idx := _find_header_end(cur)
				if h_idx >= 0:
					var head_text := cur.slice(0, h_idx).get_string_from_utf8()
					var parsed := _parse_request_head(head_text)
					conn["header_done"] = true
					conn["header_end"] = h_idx + 4
					conn["method"] = str(parsed.get("method", "GET"))
					conn["path"] = str(parsed.get("path", "/"))
					var bad := str(parsed.get("bad", ""))
					if bad != "":
						_write(conn, encode_http(http_response(400, JSON.stringify({"error": bad}))))
						return true
					var clen := int(parsed.get("content_length", 0))
					if clen > MAX_BODY_BYTES:
						_write(conn, encode_http(http_response(413, JSON.stringify({"error": "Request body is larger than 1 MiB."}))))
						return true
					conn["content_length"] = clen
			if bool(conn["header_done"]) and not bool(conn["dispatched"]):
				var total := int(conn["header_end"]) + int(conn["content_length"])
				if cur.size() >= total:
					var body := cur.slice(int(conn["header_end"]), total).get_string_from_utf8()
					conn["dispatched"] = true
					_serve(conn, str(conn["method"]), str(conn["path"]), body)
					return true
			if now - int(conn["created"]) > REQUEST_TIMEOUT_MS:
				peer.disconnect_from_host()
				return false
	elif st != StreamPeerTCP.STATUS_CONNECTING:
		return false
	if bool(conn["sent"]) and now >= int(conn["close_at"]):
		peer.disconnect_from_host()
		return false
	return true


func _write(conn: Dictionary, bytes: PackedByteArray) -> void:
	var peer: StreamPeerTCP = conn["peer"]
	conn["sent"] = true
	conn["close_at"] = Time.get_ticks_msec() + LINGER_MS
	var err: int = peer.put_data(bytes)
	if err != OK:
		conn["close_at"] = 0


func _serve(conn: Dictionary, method: String, path: String, body: String) -> void:
	if method.to_upper() == "POST" and is_capture_tool_call(body):
		_serve_capture_async(conn, method, path, body)
		return
	var resp: Dictionary = handle_http(method, path, body, resolve_app(app_override))
	_write(conn, encode_http(resp))


func _serve_capture_async(conn: Dictionary, method: String, path: String, body: String) -> void:
	## capture_view awaits rendered frames, so its response is written when it finishes.
	var resp: Dictionary = await handle_http_async(method, path, body, resolve_app(app_override))
	_write(conn, encode_http(resp))


static func _find_header_end(bytes: PackedByteArray) -> int:
	var n := bytes.size()
	var i := 0
	while i + 3 < n:
		if bytes[i] == 13 and bytes[i + 1] == 10 and bytes[i + 2] == 13 and bytes[i + 3] == 10:
			return i
		i += 1
	return -1


static func _parse_request_head(head: String) -> Dictionary:
	var out: Dictionary = {"method": "GET", "path": "/", "content_length": 0, "bad": ""}
	var lines: PackedStringArray = head.split("\r\n")
	if lines.is_empty() or str(lines[0]).strip_edges() == "":
		out["bad"] = "Empty request."
		return out
	var parts: PackedStringArray = str(lines[0]).split(" ", false)
	if parts.size() < 2:
		out["bad"] = "Malformed request line."
		return out
	out["method"] = str(parts[0]).to_upper()
	out["path"] = str(parts[1])
	for i in range(1, lines.size()):
		var line: String = str(lines[i])
		var colon := line.find(":")
		if colon <= 0:
			continue
		var key := line.substr(0, colon).strip_edges().to_lower()
		var val := line.substr(colon + 1).strip_edges()
		if key == "transfer-encoding" and val.to_lower().contains("chunked"):
			out["bad"] = "Chunked request bodies are not supported. Send Content-Length."
			return out
		if key == "content-length":
			if not val.is_valid_int():
				out["bad"] = "Invalid Content-Length header."
				return out
			out["content_length"] = maxi(0, int(val))
	return out


# ---------------------------------------------------------------------------
# HTTP helpers
# ---------------------------------------------------------------------------

static func http_response(status: int, body: String, content_type: String = "application/json", extra_headers: Dictionary = {}) -> Dictionary:
	return {"status": status, "content_type": content_type, "body": body, "headers": extra_headers}


static func encode_http(resp: Dictionary) -> PackedByteArray:
	var status := int(resp.get("status", 200))
	var reason := str(STATUS_TEXT.get(status, "OK"))
	var body := str(resp.get("body", ""))
	var body_bytes := body.to_utf8_buffer()
	var head := "HTTP/1.1 %d %s\r\n" % [status, reason]
	head += "Content-Type: %s\r\n" % str(resp.get("content_type", "application/json"))
	head += "Content-Length: %d\r\n" % body_bytes.size()
	head += "Connection: close\r\n"
	head += "Cache-Control: no-store\r\n"
	head += "Access-Control-Allow-Origin: *\r\n"
	head += "Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n"
	head += "Access-Control-Allow-Headers: Content-Type, Authorization, Mcp-Session-Id\r\n"
	var extra = resp.get("headers", {})
	if extra is Dictionary:
		for k in (extra as Dictionary):
			head += "%s: %s\r\n" % [str(k), str((extra as Dictionary)[k])]
	head += "\r\n"
	var out := head.to_utf8_buffer()
	out.append_array(body_bytes)
	return out


static func handle_http(method: String, path: String, body: String, app: Node = null) -> Dictionary:
	## Pure HTTP handler: returns {status, content_type, body, headers} without sockets.
	var m := method.to_upper()
	if m == "OPTIONS":
		return http_response(204, "", "text/plain")
	if m == "GET" or m == "HEAD":
		var info: Dictionary = {
			"service": "housewright-mcp",
			"version": SERVER_VERSION,
			"protocol": "jsonrpc-2.0/mcp",
			"bind": BIND_HOST,
			"health": true,
			"tools": tool_names(),
		}
		var payload := "" if m == "HEAD" else JSON.stringify(info)
		return http_response(200, payload, "application/json")
	if m != "POST":
		return http_response(405, JSON.stringify({"error": "Use GET, POST or OPTIONS."}))
	if body.length() > MAX_BODY_BYTES:
		return http_response(413, JSON.stringify({"error": "Request body is larger than 1 MiB."}))
	var r: Dictionary = handle_jsonrpc(body, app)
	var st := int(r.get("status", 200))
	if st == 202:
		return http_response(202, "", "application/json")
	return http_response(st, str(r.get("body", "")), "application/json")


static func handle_http_async(method: String, path: String, body: String, app: Node = null) -> Dictionary:
	## Async HTTP handler for requests that may include capture_view (awaits rendered frames).
	var m := method.to_upper()
	if m != "POST":
		return handle_http(method, path, body, app)
	var r: Dictionary = await handle_jsonrpc_async(body, app)
	var st := int(r.get("status", 200))
	if st == 202:
		return http_response(202, "", "application/json")
	return http_response(st, str(r.get("body", "")), "application/json")


# ---------------------------------------------------------------------------
# JSON-RPC / MCP
# ---------------------------------------------------------------------------

static func is_capture_tool_call(body: String) -> bool:
	## True for a JSON-RPC tools/call of capture_view (needs the async path).
	var parser := JSON.new()
	if parser.parse(body) != OK or not (parser.data is Dictionary):
		return false
	var data = parser.data
	var d: Dictionary = data
	if str(d.get("method", "")) != "tools/call":
		return false
	var params = d.get("params", {})
	if not (params is Dictionary):
		return false
	return str((params as Dictionary).get("name", "")) == "capture_view"


static func handle_jsonrpc(body: String, app: Node = null) -> Dictionary:
	## Pure synchronous JSON-RPC 2.0 handler. Returns {status: int, body: String}.
	## Notifications (no id, or method notifications/*) return {status: 202, body: ""}.
	var env := _parse_envelope(body)
	if not bool(env.get("ok", false)):
		return _rpc_http(str(env["error_body"]))
	var msg: Dictionary = env["message"]
	var id = msg.get("id", null)
	var method := str(msg.get("method", ""))
	if method == "":
		return _rpc_http(rpc_error_body(id, INVALID_REQUEST, "Missing method."))
	if method.begins_with("notifications/") or (not msg.has("id") and method != "tools/call"):
		return {"status": 202, "body": ""}
	var params = msg.get("params", {})
	if not (params is Dictionary):
		params = {}
	var res: Dictionary = _dispatch(method, id, params as Dictionary, resolve_app(app))
	return _rpc_http(str(res.get("body", "")))


static func handle_jsonrpc_async(body: String, app: Node = null) -> Dictionary:
	## Async JSON-RPC handler: same as handle_jsonrpc(), but awaits capture_view.
	var env := _parse_envelope(body)
	if not bool(env.get("ok", false)):
		return _rpc_http(str(env["error_body"]))
	var msg: Dictionary = env["message"]
	var id = msg.get("id", null)
	var method := str(msg.get("method", ""))
	if method == "":
		return _rpc_http(rpc_error_body(id, INVALID_REQUEST, "Missing method."))
	if method.begins_with("notifications/") or (not msg.has("id") and method != "tools/call"):
		return {"status": 202, "body": ""}
	var params = msg.get("params", {})
	if not (params is Dictionary):
		params = {}
	var res := await _dispatch_async(method, id, params as Dictionary, resolve_app(app))
	return _rpc_http(str(res.get("body", "")))


static func _parse_envelope(body: String) -> Dictionary:
	var json := JSON.new()
	var perr: int = json.parse(body)
	if perr != OK:
		return {"ok": false, "error_body": rpc_error_body(null, PARSE_ERROR, "Parse error: %s (line %d)." % [str(json.get_error_message()), int(json.get_error_line())])}
	var data = json.data
	if not (data is Dictionary):
		return {"ok": false, "error_body": rpc_error_body(null, INVALID_REQUEST, "JSON-RPC messages must be a single JSON object.")}
	var d: Dictionary = data
	if not d.has("method"):
		# A response or random JSON object: still answer with a JSON-RPC error.
		if d.has("result") or d.has("error") or not d.has("id"):
			return {"ok": false, "error_body": rpc_error_body(d.get("id", null), INVALID_REQUEST, "Expected a JSON-RPC request object with a method.")}
	return {"ok": true, "message": d}


static func _rpc_http(body: String) -> Dictionary:
	return {"status": 200, "body": body}


static func rpc_result_body(id, result: Variant) -> String:
	return JSON.stringify({"jsonrpc": "2.0", "id": id, "result": json_safe(result)})


static func rpc_error_body(id, code: int, message: String, data: Variant = null) -> String:
	var err: Dictionary = {"code": code, "message": message}
	if data != null:
		err["data"] = json_safe(data)
	return JSON.stringify({"jsonrpc": "2.0", "id": id, "error": err})


static func _tool_result_response(id, result: Dictionary) -> String:
	var ok := bool(result.get("ok", false))
	var text := JSON.stringify(json_safe(result))
	return rpc_result_body(id, {
		"content": [{"type": "text", "text": text}],
		"isError": not ok,
	})


static func _dispatch(method: String, id, params: Dictionary, app: Node) -> Dictionary:
	## Returns {body: <json string>} with the JSON-RPC response.
	match method:
		"initialize":
			var req_version := str(params.get("protocolVersion", "")).strip_edges()
			var result: Dictionary = {
				"protocolVersion": req_version if req_version != "" else PROTOCOL_VERSION,
				"capabilities": {"tools": {"listChanged": false}},
				"serverInfo": {"name": SERVER_NAME, "version": SERVER_VERSION},
				"instructions": "Housewright architectural studio. Project data lives in the Housewright app; mutations share its undo stack. Coordinates are metres, plan x (east) and z (south).",
			}
			return {"body": rpc_result_body(id, result)}
		"ping":
			return {"body": rpc_result_body(id, {})}
		"tools/list":
			return {"body": rpc_result_body(id, {"tools": tool_definitions()})}
		"tools/call":
			var name := str(params.get("name", "")).strip_edges()
			if name == "":
				return {"body": rpc_error_body(id, INVALID_PARAMS, "tools/call needs a tool name in params.name.")}
			var args = params.get("arguments", {})
			if not (args is Dictionary):
				return {"body": rpc_error_body(id, INVALID_PARAMS, "tools/call params.arguments must be an object.")}
			var result: Dictionary = call_tool(name, args as Dictionary, app)
			return {"body": _tool_result_response(id, result)}
		_:
			return {"body": rpc_error_body(id, METHOD_NOT_FOUND, "Unknown method: %s" % method)}


static func _dispatch_async(method: String, id, params: Dictionary, app: Node) -> Dictionary:
	if method == "tools/call":
		var name := str(params.get("name", "")).strip_edges()
		if name == "capture_view":
			var args = params.get("arguments", {})
			if not (args is Dictionary):
				return {"body": rpc_error_body(id, INVALID_PARAMS, "tools/call params.arguments must be an object.")}
			var result: Dictionary = await _tool_capture_view(args as Dictionary, app)
			return {"body": _tool_result_response(id, result)}
	var res: Dictionary = _dispatch(method, id, params, app)
	return {"body": str(res.get("body", ""))}


# ---------------------------------------------------------------------------
# Tool registry
# ---------------------------------------------------------------------------

static func tool_names() -> Array:
	return ["get_project_state", "add_level", "upsert_wall", "place_opening", "place_stair", "place_mep",
		"run_irc_validation", "run_clash_detection", "get_bom_takeoff", "capture_view", "undo", "redo"]


static func tool_definitions() -> Array:
	var num2: Dictionary = {"type": "array", "items": {"type": "number"}, "minItems": 2, "maxItems": 2}
	var tools: Array = [
		{
			"name": "get_project_state",
			"description": "Return the current Housewright project document (schema v2) and a compact state summary: levels, entity counts, active level, workspace, selection, undo/redo availability.",
			"inputSchema": {"type": "object", "properties": {}, "additionalProperties": false},
		},
		{
			"name": "add_level",
			"description": "Add a storey/level to the project. elevation_mm is the finished floor height in millimetres; foundation_type is one of slab-on-grade, pier-and-beam, full-basement, daylight-walkout.",
			"inputSchema": {
				"type": "object",
				"properties": {
					"id": {"type": "string", "description": "Optional unique level ID (generated when omitted)."},
					"name": {"type": "string"},
					"elevation_mm": {"type": "integer", "description": "Finished floor height in millimetres."},
					"ceiling_height_mm": {"type": "integer"},
					"floor_thickness_mm": {"type": "integer"},
					"foundation_type": {"type": "string", "enum": Schema.FOUNDATION_TYPES},
					"index": {"type": "integer", "description": "Optional insertion index in the level stack."},
				},
			},
		},
		{
			"name": "upsert_wall",
			"description": "Add a new wall or edit an existing wall by ID. Walls are straight and axis-aligned; a new wall must join existing walls at both ends. Coordinates are plan metres [x, z].",
			"inputSchema": {
				"type": "object",
				"properties": {
					"id": {"type": "string", "description": "Existing wall ID to edit, or optional ID for a new wall."},
					"name": {"type": "string"},
					"a": {"type": "array", "items": {"type": "number"}, "minItems": 2, "maxItems": 2, "description": "Start point [x, z] in metres."},
					"b": {"type": "array", "items": {"type": "number"}, "minItems": 2, "maxItems": 2, "description": "End point [x, z] in metres."},
					"thickness": {"type": "number", "description": "Wall thickness in metres."},
					"height": {"type": "number", "description": "Wall height in metres."},
					"kind": {"type": "string", "enum": ["exterior", "interior"]},
					"exteriorMaterial": {"type": "string"},
					"interiorMaterial": {"type": "string"},
					"levelId": {"type": "string"},
					"featured": {"type": "boolean"},
				},
			},
		},
		{
			"name": "place_opening",
			"description": "Place a door, window, slider or plain opening in a wall. offset is the distance in metres from the wall start point (a) to the opening centre.",
			"inputSchema": {
				"type": "object",
				"properties": {
					"id": {"type": "string"},
					"wallId": {"type": "string"},
					"kind": {"type": "string", "enum": ["door", "window", "slider", "opening"]},
					"offset": {"type": "number", "description": "Centre offset along the wall from point a, in metres."},
					"width": {"type": "number", "description": "Opening width in metres."},
					"height": {"type": "number", "description": "Opening height in metres."},
					"sill": {"type": "number", "description": "Sill height above the floor in metres (0 for doors)."},
					"label": {"type": "string"},
					"swing": {"type": "string"},
					"hinge": {"type": "string"},
					"gable": {"type": "boolean"},
				},
				"required": ["wallId", "kind", "offset", "width", "height"],
			},
		},
		{
			"name": "place_stair",
			"description": "Place a parametric stair on a level: straight, l-shaped, u-shaped or winder. position is the plan start point [x, z] in metres, rotation is radians; direction is up or down.",
			"inputSchema": {
				"type": "object",
				"properties": {
					"id": {"type": "string"},
					"name": {"type": "string"},
					"kind": {"type": "string", "enum": Schema.STAIR_KINDS},
					"position": {"type": "array", "items": {"type": "number"}, "minItems": 2, "maxItems": 2},
					"rotation": {"type": "number"},
					"width": {"type": "number"},
					"run": {"type": "number"},
					"rise": {"type": "number"},
					"risers": {"type": "integer"},
					"treads": {"type": "integer"},
					"direction": {"type": "string", "enum": ["up", "down"]},
					"handrails": {"type": "boolean"},
					"landing": {"type": "object"},
					"well": {"type": "object"},
					"levelId": {"type": "string"},
				},
				"required": ["position"],
			},
		},
		{
			"name": "place_mep",
			"description": "Place an MEP node or draw an MEP run. type is node or run. system is electrical, plumbing or hvac; kind must be a valid kind for that system (electrical nodes: panel/outlet/switch/fixture; electrical runs: wire-run; plumbing nodes: fixture/supply/drain/stack/cleanout; plumbing runs: supply-cold/supply-hot/drain/vent; hvac nodes: equipment/supply-register/return-register/thermostat; hvac runs: supply-duct/return-duct). Nodes need position [x, z]; runs need points [[x, z], ...].",
			"inputSchema": {
				"type": "object",
				"properties": {
					"type": {"type": "string", "enum": ["node", "run"]},
					"system": {"type": "string", "enum": Schema.MEP_SYSTEMS},
					"kind": {"type": "string"},
					"id": {"type": "string"},
					"name": {"type": "string"},
					"levelId": {"type": "string"},
					"position": {"type": "array", "items": {"type": "number"}, "minItems": 2, "maxItems": 2},
					"points": {"type": "array", "items": num2, "minItems": 2},
					"elevation": {"type": "number", "description": "Height above the level floor in metres."},
					"rotation": {"type": "number"},
					"circuit": {"type": "string"},
					"load_w": {"type": "number"},
					"diameter_mm": {"type": "number"},
					"slope": {"type": "number"},
					"notes": {"type": "string"},
				},
				"required": ["system", "kind"],
			},
		},
		{
			"name": "run_irc_validation",
			"description": "Run the advisory IRC residential code validator on the current project and return typed diagnostics plus a summary.",
			"inputSchema": {
				"type": "object",
				"properties": {"level_id": {"type": "string", "description": "Optional level ID to validate only that level."}},
			},
		},
		{
			"name": "run_clash_detection",
			"description": "Run MEP vs structure spatial clash detection (drain stacks on beams, recessed fixtures under ceiling joists, ducts clipping headers, electrical boxes in pocket-door cavities).",
			"inputSchema": {
				"type": "object",
				"properties": {"level_id": {"type": "string"}},
			},
		},
		{
			"name": "get_bom_takeoff",
			"description": "Compute the live material takeoff (lumber, sheet goods, finishes, site/foundation, MEP) with unit prices and totals from the current project.",
			"inputSchema": {
				"type": "object",
				"properties": {
					"include_sections": {"type": "boolean", "description": "Include line items (default true). Totals and meta are always returned."},
					"waste_pct": {"type": "number"},
					"sheet_waste_pct": {"type": "number"},
				},
			},
		},
		{
			"name": "capture_view",
			"description": "Capture a PNG of the live 3D view at the requested size (needs the Housewright app window; use the running server or handle_jsonrpc_async).",
			"inputSchema": {
				"type": "object",
				"properties": {
					"width": {"type": "integer", "minimum": 320, "maximum": 7680},
					"height": {"type": "integer", "minimum": 240, "maximum": 4320},
					"path": {"type": "string", "description": "Optional output path (user://, res:// or absolute). Defaults to user://exports/housewright-mcp-<stamp>.png."},
				},
			},
		},
		{
			"name": "undo",
			"description": "Undo the last project edit (same shared undo stack as the UI).",
			"inputSchema": {"type": "object", "properties": {}, "additionalProperties": false},
		},
		{
			"name": "redo",
			"description": "Redo the last undone project edit.",
			"inputSchema": {"type": "object", "properties": {}, "additionalProperties": false},
		},
	]
	return tools


# ---------------------------------------------------------------------------
# App binding and tool execution
# ---------------------------------------------------------------------------

static func resolve_app(app: Node = null) -> Node:
	if app != null and is_instance_valid(app) and app.has_method("dispatch_command"):
		return app
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		var tree: SceneTree = ml
		var node: Node = tree.root.get_node_or_null("AppState")
		if node != null and node.has_method("dispatch_command"):
			return node
	return null


static func _no_app() -> Dictionary:
	return {"ok": false, "error": "The Housewright app state is not available (run inside the app or pass an AppState node)."}


static func call_tool(name: String, args: Dictionary, app: Node = null) -> Dictionary:
	## Synchronous tool execution. capture_view is answered by _tool_capture_view() (async).
	match name:
		"get_project_state":
			return _tool_project_state(args, resolve_app(app))
		"add_level", "upsert_wall", "place_opening", "place_stair", "place_mep":
			return _tool_command(name, args, resolve_app(app))
		"run_irc_validation":
			return _tool_irc(args, resolve_app(app))
		"run_clash_detection":
			return _tool_clash(args, resolve_app(app))
		"get_bom_takeoff":
			return _tool_takeoff(args, resolve_app(app))
		"capture_view":
			return {"ok": false, "error": "capture_view renders the live 3D view: call it through the running MCP server or handle_jsonrpc_async()."}
		"undo":
			return _tool_history("undo", resolve_app(app))
		"redo":
			return _tool_history("redo", resolve_app(app))
		_:
			return {"ok": false, "error": "Unknown tool: %s" % name}


static func _tool_command(op: String, args: Dictionary, app: Node) -> Dictionary:
	if app == null:
		return _no_app()
	var res = app.call("dispatch_command", op, args)
	if not (res is Dictionary):
		return {"ok": false, "error": "The command returned no result."}
	return res


static func _tool_project_state(_args: Dictionary, app: Node) -> Dictionary:
	if app == null:
		return _no_app()
	var project: Dictionary = {}
	var raw_project = app.get("project")
	if raw_project is Dictionary:
		project = raw_project
	var ui: Dictionary = {}
	var raw_ui = app.get("ui")
	if raw_ui is Dictionary:
		ui = raw_ui
	var selection: Dictionary = {}
	var raw_sel = app.get("selection")
	if raw_sel is Dictionary:
		selection = raw_sel
	var counts: Dictionary = {}
	for key in ["levels", "walls", "openings", "rooms", "furniture", "decks", "roofs", "stairs", "mepNodes", "mepRuns", "underlays"]:
		var collection = project.get(key, [])
		counts[key] = (collection as Array).size() if collection is Array else 0
	return {
		"ok": true,
		"name": str(project.get("name", "")),
		"schemaVersion": int(project.get("schemaVersion", 0)),
		"project": json_safe(project.duplicate(true)),
		"summary": {
			"counts": counts,
			"activeLevelId": str(ui.get("activeLevelId", "")),
			"workspace": str(app.get("workspace")),
			"selection": json_safe(selection.duplicate(true)),
			"dirty": bool(app.get("dirty")),
			"filePath": str(app.get("file_path")),
			"canUndo": bool(app.call("can_undo")),
			"canRedo": bool(app.call("can_redo")),
			"undoLabel": str(app.call("undo_label")),
			"redoLabel": str(app.call("redo_label")),
		},
	}


static func _tool_irc(args: Dictionary, app: Node) -> Dictionary:
	if app == null:
		return _no_app()
	var raw_project = app.get("project")
	if not (raw_project is Dictionary):
		return _no_app()
	var project: Dictionary = raw_project
	var opts: Dictionary = {}
	if args.has("level_id") and str(args["level_id"]).strip_edges() != "":
		opts["level_id"] = str(args["level_id"]).strip_edges()
	var diagnostics: Array = IRCValidator.validate(project, opts)
	var summary: Dictionary = IRCValidator.summary(diagnostics)
	return {
		"ok": true,
		"diagnostics": json_safe(diagnostics),
		"summary": json_safe(summary),
		"rules": (IRCValidator.rule_catalog() as Array).size(),
	}


static func _tool_clash(args: Dictionary, app: Node) -> Dictionary:
	if app == null:
		return _no_app()
	var raw_project = app.get("project")
	if not (raw_project is Dictionary):
		return _no_app()
	var project: Dictionary = raw_project
	var opts: Dictionary = {}
	if args.has("level_id") and str(args["level_id"]).strip_edges() != "":
		opts["level_id"] = str(args["level_id"]).strip_edges()
	var clashes: Array = ClashDetector.detect(project, opts)
	var summary: Dictionary = ClashDetector.summary(clashes)
	return {
		"ok": true,
		"clashes": json_safe(clashes),
		"summary": json_safe(summary),
		"rules": (ClashDetector.rule_catalog() as Array).size(),
	}


static func _tool_takeoff(args: Dictionary, app: Node) -> Dictionary:
	if app == null:
		return _no_app()
	var raw_project = app.get("project")
	if not (raw_project is Dictionary):
		return _no_app()
	var project: Dictionary = raw_project
	var opts: Dictionary = {}
	if args.has("waste_pct"):
		opts["waste_pct"] = float(args["waste_pct"])
	if args.has("sheet_waste_pct"):
		opts["sheet_waste_pct"] = float(args["sheet_waste_pct"])
	var takeoff = Takeoff.compute(project, opts)
	if not (takeoff is Dictionary) or not (takeoff as Dictionary).has("totals"):
		return {"ok": false, "error": "The takeoff could not be computed for this project."}
	var t: Dictionary = takeoff
	var out: Dictionary = {
		"ok": true,
		"totals": json_safe(t.get("totals", {})),
		"meta": json_safe(t.get("meta", {})),
	}
	if bool(args.get("include_sections", true)):
		out["sections"] = json_safe(t.get("sections", []))
	return out


static func _tool_history(which: String, app: Node) -> Dictionary:
	if app == null:
		return _no_app()
	var label := str(app.call("%s_label" % which))
	var done := bool(app.call(which))
	var out: Dictionary = {
		"ok": done,
		"done": done,
		"label": label,
		"canUndo": bool(app.call("can_undo")),
		"canRedo": bool(app.call("can_redo")),
	}
	if not done:
		out["error"] = "Nothing to %s." % which
	return out


static func _find_node_with_method(node: Node, method: String) -> Node:
	for c in node.get_children():
		if c.has_method(method):
			return c
		var deeper := _find_node_with_method(c, method)
		if deeper != null:
			return deeper
	return null


static func _tool_capture_view(args: Dictionary, app: Node) -> Dictionary:
	## Renders the live 3D view to a PNG through the scene view's capture_photo() coroutine.
	var ml := Engine.get_main_loop()
	if not (ml is SceneTree):
		return {"ok": false, "error": "capture_view needs the running Housewright window."}
	var tree: SceneTree = ml
	var view: Node = _find_node_with_method(tree.root, "capture_photo")
	if view == null:
		return {"ok": false, "error": "No live 3D view is available. Open the Housewright app window to capture a view."}
	if view.has_method("photo_busy") and bool(view.call("photo_busy")):
		return {"ok": false, "error": "A capture is already running. Try again in a moment."}
	var photo: Dictionary = {}
	if app != null:
		var view_state = app.get("view")
		if view_state is Dictionary:
			var pv = (view_state as Dictionary).get("photo", {})
			if pv is Dictionary:
				photo = (pv as Dictionary).duplicate(true)
	var w := 1920
	var h := 1080
	var parts := str(photo.get("resolution", "1920x1080")).split("x")
	if parts.size() == 2:
		w = maxi(640, int(parts[0]))
		h = maxi(360, int(parts[1]))
	if args.has("width"):
		w = clampi(int(float(args["width"])), 320, 7680)
	if args.has("height"):
		h = clampi(int(float(args["height"])), 240, 4320)
	var custom_path := str(args.get("path", "")).strip_edges()
	if custom_path != "":
		photo["savePath"] = custom_path
	else:
		var stamp := Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "-")
		photo["savePath"] = "user://exports/housewright-mcp-%s-%dx%d.png" % [stamp, w, h]
	var res = await view.call("capture_photo", w, h, photo)
	if not (res is Dictionary):
		return {"ok": false, "error": "The view did not return a capture result."}
	var out: Dictionary = (res as Dictionary).duplicate(true)
	out["tool"] = "capture_view"
	return out


# ---------------------------------------------------------------------------
# JSON safety
# ---------------------------------------------------------------------------

static func json_safe(value: Variant) -> Variant:
	## Converts Godot value types (Vector2/3, Rect2, ...) into plain JSON values.
	if value == null or value is bool or value is int or value is float or value is String:
		return value
	if value is Vector2:
		var v2: Vector2 = value
		return [v2.x, v2.y]
	if value is Vector3:
		var v3: Vector3 = value
		return [v3.x, v3.y, v3.z]
	if value is Vector2i:
		var vi: Vector2i = value
		return [vi.x, vi.y]
	if value is Rect2:
		var r2: Rect2 = value
		return {"x": r2.position.x, "y": r2.position.y, "w": r2.size.x, "h": r2.size.y}
	if value is AABB:
		var bb: AABB = value
		return {"position": [bb.position.x, bb.position.y, bb.position.z], "size": [bb.size.x, bb.size.y, bb.size.z]}
	if value is Color:
		var col: Color = value
		return col.to_html(true)
	if value is Array:
		var out_arr: Array = []
		for item in (value as Array):
			out_arr.append(json_safe(item))
		return out_arr
	if value is Dictionary:
		var out_dict: Dictionary = {}
		var src: Dictionary = value
		for k in src:
			out_dict[str(k)] = json_safe(src[k])
		return out_dict
	return str(value)
