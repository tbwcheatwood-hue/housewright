extends RefCounted
## MCP / JSON-RPC tests: tool registry, pure HTTP and JSON-RPC handlers, shared undo stack and
## error handling. Uses the AppState autoload at runtime (never at compile time).

const MCP = preload("res://src/core/mcp_server.gd")

const EXPECTED_TOOLS: Array = ["get_project_state", "add_level", "upsert_wall", "place_opening", "place_stair", "place_mep", "run_irc_validation", "run_clash_detection", "get_bom_takeoff", "capture_view", "undo", "redo"]

func _app() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null("AppState")

func _rpc(method: String, params: Dictionary = {}, id: int = 1) -> Dictionary:
	var body := JSON.stringify({"jsonrpc": "2.0", "id": id, "method": method, "params": params})
	var r: Dictionary = MCP.handle_jsonrpc(body, _app())
	var parsed: Variant = JSON.parse_string(str(r.get("body", "")))
	return {"status": int(r.get("status", 0)), "raw": r.get("body", ""), "json": parsed if parsed is Dictionary else {}}

func _call_tool(name: String, args: Dictionary = {}, id: int = 1) -> Dictionary:
	var r: Dictionary = _rpc("tools/call", {"name": name, "arguments": args}, id)
	var j: Dictionary = r.get("json", {})
	var result: Dictionary = j.get("result", {}) if j.get("result", {}) is Dictionary else {}
	var text := ""
	var content = result.get("content", [])
	if content is Array and (content as Array).size() > 0 and content[0] is Dictionary:
		text = str((content[0] as Dictionary).get("text", ""))
	var data: Variant = JSON.parse_string(text) if text != "" else {}
	return {"status": int(r.get("status", 0)), "isError": bool(result.get("isError", true)), "data": data if data is Dictionary else {}, "json": j}

func run(report: Callable) -> void:
	var app: Node = _app()
	report.call("AppState autoload is available", app != null)
	if app == null:
		return
	var before_snapshot := JSON.stringify(app.get("project"))
	var before_levels: int = ((app.get("project") as Dictionary).get("levels", []) as Array).size()
	var before_furniture: int = ((app.get("project") as Dictionary).get("furniture", []) as Array).size()

	# --- Registry and server configuration.
	report.call("MCP server is localhost-only with default port 8765", str(MCP.BIND_HOST) == "127.0.0.1" and int(MCP.DEFAULT_PORT) == 8765)
	report.call("tool_names lists the 12 required tools", MCP.tool_names() == EXPECTED_TOOLS, str(MCP.tool_names()))
	var defs: Array = MCP.tool_definitions()
	var defs_ok := defs.size() == 12
	var def_names: Array = []
	for d in defs:
		if not (d is Dictionary):
			defs_ok = false
			continue
		var dd: Dictionary = d
		def_names.append(str(dd.get("name", "")))
		var schema = dd.get("inputSchema", null)
		if not (schema is Dictionary) or str((schema as Dictionary).get("type", "")) != "object" or str(dd.get("description", "")) == "":
			defs_ok = false
	report.call("tool definitions all have descriptions and object input schemas", defs_ok and def_names == EXPECTED_TOOLS, str(def_names))

	# --- JSON-RPC protocol.
	var init: Dictionary = _rpc("initialize", {"protocolVersion": "2025-03-26", "capabilities": {}, "clientInfo": {"name": "test", "version": "1"}})
	var init_res: Dictionary = init.get("json", {}).get("result", {})
	report.call("initialize returns protocol version, tools capability and server info", int(init.get("status", 0)) == 200 and str(init_res.get("protocolVersion", "")) == "2025-03-26" and (init_res.get("capabilities", {}) as Dictionary).has("tools") and str((init_res.get("serverInfo", {}) as Dictionary).get("name", "")) == "housewright", str(init_res))
	var init_other: Dictionary = _rpc("initialize", {"protocolVersion": "2099-01-01"}, 2)
	report.call("initialize echoes the requested protocol version", str((init_other.get("json", {}).get("result", {}) as Dictionary).get("protocolVersion", "")) == "2099-01-01")
	var notif: Dictionary = MCP.handle_jsonrpc("{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}", app)
	report.call("notifications get HTTP 202 and an empty body", int(notif.get("status", 0)) == 202 and str(notif.get("body", "x")) == "")
	var ping: Dictionary = _rpc("ping")
	report.call("ping returns an empty result", ping.get("json", {}).get("result", null) is Dictionary)
	var listed: Dictionary = _rpc("tools/list")
	var list_tools: Array = (listed.get("json", {}).get("result", {}) as Dictionary).get("tools", [])
	report.call("tools/list returns all 12 tools with schemas", list_tools.size() == 12 and list_tools.all(func(t): return t is Dictionary and (t as Dictionary).get("inputSchema", null) is Dictionary))
	var parsed_id: Dictionary = _rpc("ping", {}, 77)
	report.call("responses echo the JSON-RPC id and version", int(parsed_id.get("json", {}).get("id", -1)) == 77 and str(parsed_id.get("json", {}).get("jsonrpc", "")) == "2.0")

	# --- Read-only tools.
	var state: Dictionary = _call_tool("get_project_state")
	var sdata: Dictionary = state.get("data", {})
	var summary: Dictionary = sdata.get("summary", {})
	var counts: Dictionary = summary.get("counts", {})
	var project: Dictionary = app.get("project")
	report.call("get_project_state returns the live project and counts", not state.isError and bool(sdata.get("ok", false)) and str(sdata.get("name", "")) == str(project.get("name", "")) and int(sdata.get("schemaVersion", 0)) == 2 and int(counts.get("walls", -1)) == (project.get("walls", []) as Array).size() and int(counts.get("openings", -1)) == (project.get("openings", []) as Array).size() and str(summary.get("activeLevelId", "")) == str((app.get("ui") as Dictionary).get("activeLevelId", "")), str(summary))
	var irc: Dictionary = _call_tool("run_irc_validation")
	var irc_data: Dictionary = irc.get("data", {})
	var irc_sum: Dictionary = irc_data.get("summary", {})
	report.call("run_irc_validation returns the demo's 4 warnings and 15 rules", not irc.isError and int(irc_sum.get("total", -1)) == 4 and int(irc_sum.get("warnings", -1)) == 4 and int(irc_sum.get("errors", -1)) == 0 and int(irc_data.get("rules", 0)) == 15 and (irc_data.get("diagnostics", []) as Array).size() == 4, str(irc_sum))
	var clash: Dictionary = _call_tool("run_clash_detection")
	var clash_data: Dictionary = clash.get("data", {})
	report.call("run_clash_detection returns no demo clashes and 4 rules", not clash.isError and int(clash_data.get("summary", {}).get("total", -1)) == 0 and int(clash_data.get("rules", 0)) == 4, str(clash_data.get("summary", {})))
	var bom: Dictionary = _call_tool("get_bom_takeoff")
	var bom_data: Dictionary = bom.get("data", {})
	var bom_totals: Dictionary = bom_data.get("totals", {})
	report.call("get_bom_takeoff returns the demo total and 27 line items", not bom.isError and absf(float(bom_totals.get("cost", 0.0)) - 37469.83) < 0.01 and int((bom_data.get("meta", {}) as Dictionary).get("section_count", 0)) == 27, str(bom_totals))
	var bom_brief: Dictionary = _call_tool("get_bom_takeoff", {"include_sections": false})
	report.call("get_bom_takeoff can omit sections", not bom_brief.isError and (bom_brief.get("data", {}).get("sections", []) as Array).is_empty() and absf(float(bom_brief.get("data", {}).get("totals", {}).get("cost", 0.0)) - 37469.83) < 0.01)

	# --- Mutations share the app's undo stack.
	var lv: Dictionary = _call_tool("add_level", {"name": "MCP Upper", "elevation_mm": 3300, "id": "mcp-upper"})
	var proj_after_add: Dictionary = app.get("project")
	var ids: Array = (proj_after_add.get("levels", []) as Array).map(func(l): return str((l as Dictionary).get("id", "")))
	report.call("add_level through MCP adds the level to the live project", not lv.isError and bool(lv.get("data", {}).get("ok", false)) and ids.has("mcp-upper") and (proj_after_add.get("levels", []) as Array).size() == before_levels + 1, str(lv.get("data", {}).get("error", "")))
	var lv_bad: Dictionary = _call_tool("add_level", {"name": "Bad", "elevation_mm": 100, "id": "mcp-upper"})
	report.call("add_level with a duplicate id returns a tool error", lv_bad.isError and bool(lv_bad.get("data", {}).get("ok", true)) == false and str(lv_bad.get("data", {}).get("error", "")) != "", str(lv_bad.get("data", {})))
	var undo1: Dictionary = _call_tool("undo")
	report.call("undo tool reverts the MCP edit", not undo1.isError and bool(undo1.get("data", {}).get("done", false)) and ((app.get("project") as Dictionary).get("levels", []) as Array).size() == before_levels)
	var redo1: Dictionary = _call_tool("redo")
	report.call("redo tool reapplies the MCP edit", not redo1.isError and bool(redo1.get("data", {}).get("done", false)) and ((app.get("project") as Dictionary).get("levels", []) as Array).size() == before_levels + 1)
	var undo2: Dictionary = _call_tool("undo")
	var restored_ok: bool = not undo2.isError and JSON.stringify(app.get("project")) == before_snapshot
	report.call("the project is byte-identical to the snapshot after undo", restored_ok and ((app.get("project") as Dictionary).get("levels", []) as Array).size() == before_levels)
	# place_furniture through the shared command path (also proves non-MCP ops are not exposed as tools).
	var furn_move: Dictionary = _call_tool("place_mep", {"type": "node", "system": "electrical", "kind": "outlet", "position": [1.0, 1.0], "id": "mcp-outlet-1"})
	var mep_nodes: Array = ((app.get("project") as Dictionary).get("mepNodes", []) as Array)
	report.call("place_mep through MCP adds a node and is undoable", not furn_move.isError and mep_nodes.size() == 1 and str((mep_nodes[0] as Dictionary).get("id", "")) == "mcp-outlet-1", str(furn_move.get("data", {}).get("error", "")))
	var undo3: Dictionary = _call_tool("undo")
	report.call("undo removes the MCP MEP node", not undo3.isError and ((app.get("project") as Dictionary).get("mepNodes", []) as Array).is_empty())
	report.call("furniture count is unchanged by the MCP tests", ((app.get("project") as Dictionary).get("furniture", []) as Array).size() == before_furniture)

	# --- Error handling.
	var bad_method: Dictionary = _rpc("does/not/exist")
	report.call("unknown JSON-RPC method returns error -32601", int((bad_method.get("json", {}).get("error", {}) as Dictionary).get("code", 0)) == -32601, str(bad_method.get("json", {})))
	var bad_json: Dictionary = MCP.handle_jsonrpc("{not json at all", app)
	var bad_json_parsed: Variant = JSON.parse_string(str(bad_json.get("body", "")))
	report.call("malformed JSON returns error -32700", int(bad_json.get("status", 0)) == 200 and bad_json_parsed is Dictionary and int(((bad_json_parsed as Dictionary).get("error", {}) as Dictionary).get("code", 0)) == -32700, str(bad_json.get("body", "")))
	var bad_tool: Dictionary = _call_tool("no_such_tool")
	report.call("unknown tool call returns isError", bad_tool.isError and bool(bad_tool.get("data", {}).get("ok", true)) == false)
	var missing_args: Dictionary = _call_tool("place_opening", {})
	report.call("tool call with bad arguments returns isError and leaves the project unchanged", missing_args.isError and JSON.stringify(app.get("project")) == before_snapshot, str(missing_args.get("data", {}).get("error", "")))
	var no_name: Dictionary = _rpc("tools/call", {"arguments": {}})
	report.call("tools/call without a name returns -32602", int((no_name.get("json", {}).get("error", {}) as Dictionary).get("code", 0)) == -32602)
	var capture_sync: Dictionary = _call_tool("capture_view")
	report.call("capture_view without a live view returns a clear error", capture_sync.isError and str(capture_sync.get("data", {}).get("error", "")).to_lower().contains("view"), str(capture_sync.get("data", {}).get("error", "")))
	var empty_proj: Dictionary = _call_tool("get_project_state", {"unexpected": true})
	report.call("get_project_state tolerates extra arguments", not empty_proj.isError and bool(empty_proj.get("data", {}).get("ok", false)))

	# --- Pure HTTP handler.
	var health: Dictionary = MCP.handle_http("GET", "/health", "", app)
	var health_json: Variant = JSON.parse_string(str(health.get("body", "")))
	report.call("GET /health returns service info with 12 tools", int(health.get("status", 0)) == 200 and health_json is Dictionary and bool((health_json as Dictionary).get("health", false)) and ((health_json as Dictionary).get("tools", []) as Array).size() == 12 and str((health_json as Dictionary).get("bind", "")) == "127.0.0.1", str(health.get("status", 0)))
	var preflight: Dictionary = MCP.handle_http("OPTIONS", "/mcp", "", app)
	report.call("OPTIONS preflight returns 204", int(preflight.get("status", 0)) == 204)
	var put: Dictionary = MCP.handle_http("PUT", "/mcp", "", app)
	report.call("PUT is rejected with 405", int(put.get("status", 0)) == 405)
	var post_body := JSON.stringify({"jsonrpc": "2.0", "id": 5, "method": "tools/list"})
	var post: Dictionary = MCP.handle_http("POST", "/mcp", post_body, app)
	var post_json: Variant = JSON.parse_string(str(post.get("body", "")))
	report.call("POST /mcp serves JSON-RPC over the HTTP handler", int(post.get("status", 0)) == 200 and str(post.get("content_type", "")) == "application/json" and post_json is Dictionary and (((post_json as Dictionary).get("result", {}) as Dictionary).get("tools", []) as Array).size() == 12)
	var big: Dictionary = MCP.handle_http("POST", "/mcp", "x".repeat(1100000), app)
	report.call("oversized request bodies are rejected with 413", int(big.get("status", 0)) == 413)

	# --- Real socket bind on localhost.
	var srv: Variant = MCP.new()
	var port: int = 18900 + (int(Time.get_ticks_usec()) % 400)
	var started: Dictionary = srv.start(port)
	report.call("server starts on 127.0.0.1 with a chosen port", bool(started.get("ok", false)) and srv.is_running() and srv.port() == port and str(started.get("host", "")) == "127.0.0.1", str(started))
	srv.stop()
	report.call("server lifecycle stops cleanly", not srv.is_running())
	var bad_port: Dictionary = srv.start(80)
	report.call("server refuses privileged ports below 1024", bool(bad_port.get("ok", true)) == false and str(srv.last_error()) != "")

	report.call("MCP tests restored the live project to its original state", JSON.stringify(app.get("project")) == before_snapshot and ((app.get("project") as Dictionary).get("levels", []) as Array).size() == before_levels)
