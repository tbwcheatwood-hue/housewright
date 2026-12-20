extends RefCounted
class_name HWFurniture
## Procedural furniture library. Each item is built from the project record's type,
## width/depth/height, material and variant. Local origin is the footprint centre, base at y=0,
## front faces local +Z. HWCabinBuilder positions and tags the meshes.

const Kit = preload("res://src/art/mesh_kit.gd")
const Interop = preload("res://src/core/gltf_interop.gd")

# Loaded custom glTF models, keyed by asset path and modified time. Each entry holds the
# generated template scene plus its bounds; every placement duplicates the template so
# several furniture items can share one imported .glb.
static var _asset_cache: Dictionary = {}

static func b(root: Node, size: Vector3, pos: Vector3, mat: String, rot: Vector3 = Vector3.ZERO, shadow: bool = true) -> MeshInstance3D:
	return Kit.box(root, size, pos, mat, "", false, "none", "", false, rot, shadow)

static func c(root: Node, r_top: float, r_bottom: float, height: float, pos: Vector3, mat: String, rot: Vector3 = Vector3.ZERO, seg: int = 12, cap_top: bool = true, cap_bottom: bool = true, shadow: bool = true) -> MeshInstance3D:
	return Kit.cyl(root, r_top, r_bottom, height, pos, mat, "", false, "none", "", false, rot, seg, cap_top, cap_bottom, shadow)

static func s(root: Node, radius: float, pos: Vector3, scale: Vector3, mat: String, rot: Vector3 = Vector3.ZERO, seg: int = 12, shadow: bool = true) -> MeshInstance3D:
	return Kit.sphere(root, radius, pos, scale, mat, "", false, "none", "", false, seg, rot, shadow)

static func build_item(item: Dictionary, context: Dictionary = {}) -> Node3D:
	var root := Node3D.new()
	root.name = "Item_%s" % str(item.get("id", "item"))
	var t := str(item.get("type", "decor"))
	var w := float(item.get("width", 0.6))
	var d := float(item.get("depth", 0.6))
	var h := float(item.get("height", 0.6))
	var mat := str(item.get("material", "oak-furniture"))
	var variant := str(item.get("variant", ""))
	var asset := str(item.get("asset", ""))
	# Custom glTF furniture: type "custom" or any item backed by an asset path (.glb / .gltf).
	if t == "custom" or asset != "":
		if asset == "":
			_custom_fallback(root, w, d, h)
		else:
			_custom_asset(root, asset, w, d, h)
		return root
	match t:
		"sofa": _sofa(root, w, d, h, mat)
		"armchair": _armchair(root, w, d, h, mat)
		"coffee-table": _coffee_table(root, w, d, h, mat)
		"side-table": _side_table(root, w, d, h, mat)
		"dining-table", "deck-table": _table(root, w, d, h, mat)
		"dining-chair": _chair(root, w, d, h, mat)
		"stool": _stool(root, w, d, h, mat)
		"kitchen-run": _kitchen_run(root, w, d, h, mat, variant)
		"range": _range(root, w, d, h, mat)
		"fridge": _fridge(root, w, d, h, mat)
		"kitchen-island": _island(root, w, d, h, mat)
		"bed": _bed(root, w, d, h, mat)
		"nightstand": _nightstand(root, w, d, h, mat)
		"dresser": _dresser(root, w, d, h, mat)
		"wardrobe": _wardrobe(root, w, d, h, mat)
		"bathtub": _bathtub(root, w, d, h)
		"toilet": _toilet(root, w, d, h)
		"vanity": _vanity(root, w, d, h, mat)
		"rug": _rug(root, w, d, mat)
		"plant": _plant(root, w, d, h, mat)
		"decor": _decor(root, w, d, h, mat)
		"floor-lamp": _floor_lamp(root, w, d, h, mat)
		"pendant": _pendant(root, w, d, h, mat, float(context.get("ceiling_local", 3.0)))
		"deck-chair": _deck_chair(root, w, d, h, mat)
	return root

# ---------------------------------------------------------------------------
# Custom glTF assets
# ---------------------------------------------------------------------------

static func clear_asset_cache() -> void:
	## Drops cached template scenes (for example after an asset file was replaced on disk).
	_asset_cache.clear()

static func _asset_key(asset_path: String) -> String:
	var abs_path := ProjectSettings.globalize_path(asset_path) if asset_path.begins_with("res://") or asset_path.begins_with("user://") else asset_path
	var mtime: int = FileAccess.get_modified_time(abs_path) if FileAccess.file_exists(abs_path) else 0
	return "%s|%d" % [asset_path, mtime]

static func _load_custom_asset(asset_path: String) -> Dictionary:
	var key := _asset_key(asset_path)
	if _asset_cache.has(key):
		return _asset_cache[key]
	var res: Dictionary = Interop.import_glb(asset_path)
	if bool(res.get("ok", false)):
		_asset_cache[key] = res
	return res

static func _custom_fallback(root: Node3D, w: float, d: float, h: float) -> void:
	# Neutral block so a custom item with a broken or empty asset never crashes the scene.
	var bw: float = maxf(0.05, w)
	var bd: float = maxf(0.05, d)
	var bh: float = maxf(0.05, h)
	b(root, Vector3(bw, bh, bd), Vector3(0, bh * 0.5, 0), "missing")

static func _custom_asset(root: Node3D, asset_path: String, w: float, d: float, h: float) -> void:
	## Instances a cached glTF template under the item root, scaled to the item footprint and
	## height, centred on the item position with its base at local y = 0.
	var loaded: Dictionary = _load_custom_asset(asset_path)
	var template = loaded.get("root", null)
	if not bool(loaded.get("ok", false)) or template == null or not (template is Node3D):
		_custom_fallback(root, w, d, h)
		return
	var bounds: AABB = loaded.get("bounds", AABB())
	var sx: float = bounds.size.x if bounds.size.x > 0.0001 else 1.0
	var sy: float = bounds.size.y if bounds.size.y > 0.0001 else 1.0
	var sz: float = bounds.size.z if bounds.size.z > 0.0001 else 1.0
	var holder := Node3D.new()
	holder.name = "AssetFit"
	holder.scale = Vector3(maxf(0.05, w) / sx, maxf(0.05, h) / sy, maxf(0.05, d) / sz)
	var inst: Node = (template as Node3D).duplicate()
	inst.name = "AssetModel"
	if inst is Node3D:
		(inst as Node3D).position = -Vector3(bounds.position.x + bounds.size.x * 0.5, bounds.position.y, bounds.position.z + bounds.size.z * 0.5)
	holder.add_child(inst)
	root.add_child(holder)

# ---------------------------------------------------------------------------
# Seating and tables
# ---------------------------------------------------------------------------

static func _legs(root: Node, w: float, d: float, h: float, mat: String, radius: float = 0.028, inset: float = 0.09, top_y: float = -1.0) -> void:
	var lh: float = h if top_y < 0.0 else top_y
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			c(root, radius * 0.82, radius, lh, Vector3(sx * (w * 0.5 - inset), lh * 0.5, sz * (d * 0.5 - inset)), mat, Vector3.ZERO, 8)

static func _sofa(root: Node, w: float, d: float, h: float, mat: String) -> void:
	var seat_h := 0.42
	b(root, Vector3(w, 0.24, d), Vector3(0, 0.32, 0), mat)
	b(root, Vector3(w, 0.52, 0.18), Vector3(0, h - 0.28, -d * 0.5 + 0.1), mat, Vector3(-0.09, 0, 0))
	var seats := 3
	var inner := w - 0.36
	for i in seats:
		var cw: float = inner / float(seats)
		var cx: float = -inner * 0.5 + cw * (float(i) + 0.5)
		s(root, 0.5, Vector3(cx, 0.535, 0.06), Vector3(cw * 0.97, 0.21, d - 0.3), mat, Vector3.ZERO, 16)
		s(root, 0.5, Vector3(cx, 0.76, -d * 0.5 + 0.23), Vector3(cw * 0.92, 0.48, 0.22), mat, Vector3(-0.12, 0, 0), 16)
	for sx in [-1.0, 1.0]:
		b(root, Vector3(0.17, 0.52, d - 0.04), Vector3(sx * (w * 0.5 - 0.085), 0.5, 0.01), mat)
		s(root, 0.5, Vector3(sx * (w * 0.5 - 0.085), 0.75, 0.01), Vector3(0.19, 0.1, d - 0.08), mat, Vector3.ZERO, 12)
	# Loose linen cushions and a throw.
	s(root, 0.28, Vector3(-w * 0.3, 0.72, -0.06), Vector3(0.42, 0.44, 0.18), "linen-green", Vector3(0.15, 0.45, 0.1), 12, false)
	s(root, 0.26, Vector3(w * 0.29, 0.7, -0.04), Vector3(0.4, 0.4, 0.18), "rug-jute", Vector3(0.1, -0.35, -0.08), 12, false)
	b(root, Vector3(0.5, 0.045, d * 0.62), Vector3(w * 0.16, 0.6, 0.1), "linen-white", Vector3(0.02, 0.08, 0), false)
	_legs(root, w, d, 0.2, "walnut", 0.03, 0.11, 0.2)

static func _armchair(root: Node, w: float, d: float, h: float, mat: String) -> void:
	b(root, Vector3(w, 0.22, d), Vector3(0, 0.32, 0), mat)
	b(root, Vector3(w, 0.52, 0.16), Vector3(0, h - 0.26, -d * 0.5 + 0.1), mat, Vector3(-0.12, 0, 0))
	s(root, 0.5, Vector3(0, 0.52, 0.04), Vector3(w - 0.3, 0.24, d - 0.3), mat, Vector3.ZERO, 16)
	s(root, 0.5, Vector3(0, 0.74, -d * 0.5 + 0.22), Vector3(w - 0.34, 0.46, 0.22), mat, Vector3(-0.13, 0, 0), 16)
	for sx in [-1.0, 1.0]:
		b(root, Vector3(0.14, 0.42, d - 0.06), Vector3(sx * (w * 0.5 - 0.07), 0.48, 0), mat)
		s(root, 0.5, Vector3(sx * (w * 0.5 - 0.07), 0.69, 0), Vector3(0.16, 0.1, d - 0.12), mat, Vector3.ZERO, 12)
	_legs(root, w, d, 0.2, "walnut", 0.028, 0.09, 0.2)

static func _coffee_table(root: Node, w: float, d: float, h: float, mat: String) -> void:
	b(root, Vector3(w, 0.055, d), Vector3(0, h - 0.0275, 0), mat)
	b(root, Vector3(w - 0.18, 0.03, d - 0.16), Vector3(0, 0.15, 0), mat)
	_legs(root, w, d, 0.2, mat, 0.032, 0.1, h - 0.055)
	for sx in [-1.0, 1.0]:
		b(root, Vector3(0.035, 0.03, d - 0.26), Vector3(sx * (w * 0.5 - 0.1), h - 0.07, 0), mat, Vector3.ZERO, false)

static func _side_table(root: Node, w: float, d: float, h: float, mat: String) -> void:
	c(root, w * 0.46, w * 0.46, 0.045, Vector3(0, h - 0.0225, 0), mat, Vector3.ZERO, 24)
	c(root, 0.035, 0.045, h - 0.08, Vector3(0, (h - 0.08) * 0.5 + 0.02, 0), mat, Vector3.ZERO, 12)
	c(root, w * 0.34, w * 0.36, 0.035, Vector3(0, 0.0175, 0), mat, Vector3.ZERO, 20)

static func _table(root: Node, w: float, d: float, h: float, mat: String) -> void:
	b(root, Vector3(w, 0.06, d), Vector3(0, h - 0.03, 0), mat)
	b(root, Vector3(w - 0.22, 0.075, 0.035), Vector3(0, h - 0.098, d * 0.5 - 0.13), mat)
	b(root, Vector3(w - 0.22, 0.075, 0.035), Vector3(0, h - 0.098, -d * 0.5 + 0.13), mat)
	b(root, Vector3(0.035, 0.075, d - 0.26), Vector3(w * 0.5 - 0.13, h - 0.098, 0), mat)
	b(root, Vector3(0.035, 0.075, d - 0.26), Vector3(-w * 0.5 + 0.13, h - 0.098, 0), mat)
	_legs(root, w, d, 0.2, mat, 0.036, 0.11, h - 0.06)

static func _chair(root: Node, w: float, d: float, h: float, mat: String) -> void:
	b(root, Vector3(w * 0.92, 0.05, d * 0.88), Vector3(0, 0.455, 0), mat)
	b(root, Vector3(w * 0.82, 0.035, d * 0.76), Vector3(0, 0.497, 0.02), "linen", Vector3.ZERO, false)
	# Back legs continue up to carry the curved-looking back rail.
	for sx in [-1.0, 1.0]:
		c(root, 0.022, 0.028, 0.45, Vector3(sx * (w * 0.5 - 0.055), 0.225, d * 0.5 - 0.06), mat, Vector3.ZERO, 8)
		c(root, 0.024, 0.028, 0.98, Vector3(sx * (w * 0.5 - 0.055), 0.49, -d * 0.5 + 0.075), mat, Vector3(-0.085, 0, 0), 8)
	b(root, Vector3(w * 0.84, 0.17, 0.04), Vector3(0, h - 0.12, -d * 0.5 + 0.035), mat, Vector3(-0.085, 0, 0))
	for k in 3:
		c(root, 0.012, 0.012, 0.32, Vector3(-w * 0.25 + float(k) * w * 0.25, 0.69, -d * 0.5 + 0.085), mat, Vector3(-0.085, 0, 0), 6, true, true, false)

static func _stool(root: Node, w: float, d: float, h: float, mat: String) -> void:
	c(root, w * 0.5, w * 0.5, 0.05, Vector3(0, h - 0.025, 0), mat, Vector3.ZERO, 24)
	for k in 4:
		var ang := PI * 0.25 + float(k) * PI * 0.5
		var top := Vector3(cos(ang) * w * 0.26, h - 0.05, sin(ang) * d * 0.24)
		var bottom := Vector3(cos(ang) * w * 0.4, 0.0, sin(ang) * d * 0.38)
		Kit.beam_between(root, bottom, top, 0.022, mat, "", false, "none", "", false, 8)
	# Footrest ring approximated by four brass rods.
	for k in 4:
		var a0 := PI * 0.25 + float(k) * PI * 0.5
		var a1 := a0 + PI * 0.5
		var p0 := Vector3(cos(a0) * w * 0.34, 0.24, sin(a0) * d * 0.32)
		var p1 := Vector3(cos(a1) * w * 0.34, 0.24, sin(a1) * d * 0.32)
		Kit.beam_between(root, p0, p1, 0.012, "brass", "", false, "none", "", false, 6, false)

static func _deck_chair(root: Node, w: float, d: float, h: float, mat: String) -> void:
	var frame_mat := "oak-furniture"
	b(root, Vector3(w * 0.9, 0.055, d * 0.7), Vector3(0, 0.4, 0.03), frame_mat)
	s(root, 0.5, Vector3(0, 0.455, 0.04), Vector3(w * 0.82, 0.12, d * 0.62), mat, Vector3.ZERO, 14)
	b(root, Vector3(w * 0.9, 0.5, 0.05), Vector3(0, 0.71, -d * 0.35), frame_mat, Vector3(-0.24, 0, 0))
	s(root, 0.5, Vector3(0, 0.725, -d * 0.33), Vector3(w * 0.82, 0.48, 0.075), mat, Vector3(-0.24, 0, 0), 14)
	for sx in [-1.0, 1.0]:
		b(root, Vector3(0.055, 0.045, d * 0.74), Vector3(sx * (w * 0.5 - 0.03), 0.61, 0.03), frame_mat)
		# Front leg and arm support.
		c(root, 0.022, 0.025, 0.57, Vector3(sx * (w * 0.5 - 0.03), 0.285, d * 0.36), frame_mat, Vector3.ZERO, 8)
		c(root, 0.022, 0.025, 0.4, Vector3(sx * (w * 0.5 - 0.03), 0.2, -d * 0.36), frame_mat, Vector3.ZERO, 8)
		c(root, 0.022, 0.022, 0.52, Vector3(sx * (w * 0.5 - 0.03), 0.75, -d * 0.38), frame_mat, Vector3(-0.24, 0, 0), 8)
	b(root, Vector3(w * 0.86, 0.045, 0.045), Vector3(0, 0.23, d * 0.37), frame_mat)

# ---------------------------------------------------------------------------
# Kitchen
# ---------------------------------------------------------------------------

static func _cabinet_fronts(root: Node, w: float, y0: float, y1: float, z_front: float, mat: String, panels: int = -1, handle_y: float = -1.0) -> void:
	var n: int = panels if panels > 0 else maxi(1, int(round(w / 0.55)))
	var pw := w / float(n)
	for i in n:
		var cx: float = -w * 0.5 + pw * (float(i) + 0.5)
		b(root, Vector3(pw - 0.018, (y1 - y0) - 0.018, 0.02), Vector3(cx, (y0 + y1) * 0.5, z_front), mat, Vector3.ZERO, false)
		var hy: float = handle_y if handle_y > 0.0 else (y1 - 0.075)
		b(root, Vector3(minf(0.19, pw * 0.45), 0.016, 0.022), Vector3(cx, hy, z_front + 0.021), "brass", Vector3.ZERO, false)

static func _kitchen_run(root: Node, w: float, d: float, h: float, mat: String, variant: String) -> void:
	b(root, Vector3(w, 0.1, d * 0.78), Vector3(0, 0.05, -d * 0.08), "charcoal-metal")
	b(root, Vector3(w, h - 0.145, d - 0.04), Vector3(0, 0.1 + (h - 0.145) * 0.5, -0.02), mat)
	_cabinet_fronts(root, w, 0.13, h - 0.05, d * 0.5 - 0.03, mat)
	b(root, Vector3(w + 0.025, 0.048, d + 0.035), Vector3(0, h + 0.024, 0.01), "counter-stone")
	if variant == "sink":
		# Inset sink and brass gooseneck tap under the west window.
		b(root, Vector3(w * 0.5, 0.012, d * 0.62), Vector3(0, h + 0.052, 0.02), "smoked-metal")
		b(root, Vector3(w * 0.43, 0.012, d * 0.5), Vector3(0, h + 0.058, 0.02), "charcoal-metal", Vector3.ZERO, false)
		c(root, 0.017, 0.02, 0.3, Vector3(0, h + 0.2, -d * 0.28), "brass", Vector3.ZERO, 10)
		Kit.beam_between(root, Vector3(0, h + 0.35, -d * 0.28), Vector3(0, h + 0.35, -d * 0.03), 0.015, "brass", "", false, "none", "", false, 8)
		Kit.beam_between(root, Vector3(0, h + 0.35, -d * 0.03), Vector3(0, h + 0.28, -d * 0.02), 0.013, "brass", "", false, "none", "", false, 8)
		c(root, 0.012, 0.012, 0.07, Vector3(w * 0.3, h + 0.32, -d * 0.34), "brass", Vector3.ZERO, 8)
		# Under-cabinet warm strip, upper cabinets and tiled splashback.
		b(root, Vector3(w * 0.96, 0.022, 0.05), Vector3(0, 1.575, -d * 0.5 + 0.18), "emissive-warm", Vector3.ZERO, false)
		b(root, Vector3(w, 0.68, 0.34), Vector3(0, 1.93, -d * 0.5 + 0.17), mat)
		var n := 2
		for i in n:
			var cw := w / float(n)
			var cx: float = -w * 0.5 + cw * (float(i) + 0.5)
			b(root, Vector3(cw - 0.018, 0.655, 0.02), Vector3(cx, 1.93, -d * 0.5 + 0.35), mat, Vector3.ZERO, false)
			b(root, Vector3(0.016, 0.14, 0.022), Vector3(cx + (cw * 0.5 - 0.06) * (-1.0 if i == 0 else 1.0), 1.75, -d * 0.5 + 0.372), "brass", Vector3.ZERO, false)
		# Styled objects on the counter.
		c(root, 0.075, 0.055, 0.2, Vector3(-w * 0.36, h + 0.148, d * 0.14), "bath-tile", Vector3.ZERO, 12)
		s(root, 0.09, Vector3(w * 0.34, h + 0.13, d * 0.08), Vector3(1.0, 0.7, 1.0), "leaf", Vector3.ZERO, 10, false)
		c(root, 0.06, 0.05, 0.1, Vector3(w * 0.34, h + 0.095, d * 0.08), "terracotta", Vector3.ZERO, 12)

static func _range(root: Node, w: float, d: float, h: float, mat: String) -> void:
	b(root, Vector3(w, 0.08, d * 0.8), Vector3(0, 0.04, -d * 0.06), "charcoal-metal")
	b(root, Vector3(w, h - 0.11, d - 0.02), Vector3(0, 0.08 + (h - 0.11) * 0.5, -0.01), mat)
	b(root, Vector3(w * 0.86, 0.52, 0.022), Vector3(0, 0.49, d * 0.5 - 0.005), "glass")
	b(root, Vector3(w * 0.82, 0.03, 0.05), Vector3(0, 0.79, d * 0.5 + 0.025), "brass")
	b(root, Vector3(w * 0.94, 0.02, d * 0.82), Vector3(0, h + 0.01, 0), "glass")
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			c(root, 0.095, 0.095, 0.014, Vector3(sx * w * 0.23, h + 0.026, sz * d * 0.22), "smoked-metal", Vector3.ZERO, 16, true, true, false)
	for i in 4:
		var kx: float = -w * 0.36 + float(i) * w * 0.24
		c(root, 0.025, 0.025, 0.03, Vector3(kx, h - 0.075, d * 0.5 + 0.02), "brass", Vector3(PI * 0.5, 0, 0), 12, true, true, false)
	# Canopy hood and duct.
	b(root, Vector3(w + 0.1, 0.16, d * 0.84), Vector3(0, 1.72, -0.01), "smoked-metal")
	b(root, Vector3(w * 0.42, 1.12, d * 0.48), Vector3(0, 2.34, -d * 0.18), "smoked-metal")
	b(root, Vector3(w + 0.02, 0.02, d * 0.5), Vector3(0, 1.63, d * 0.05), "emissive-warm", Vector3.ZERO, false)

static func _fridge(root: Node, w: float, d: float, h: float, mat: String) -> void:
	b(root, Vector3(w, 0.06, d * 0.86), Vector3(0, 0.03, -d * 0.05), "charcoal-metal")
	b(root, Vector3(w, h - 0.07, d), Vector3(0, 0.07 + (h - 0.07) * 0.5, 0), mat)
	var fz := d * 0.5 + 0.012
	b(root, Vector3(w - 0.025, h * 0.62, 0.022), Vector3(0, 0.1 + h * 0.69, fz), mat, Vector3.ZERO, false)
	b(root, Vector3(w - 0.025, h * 0.3, 0.022), Vector3(0, 0.08 + h * 0.17, fz), mat, Vector3.ZERO, false)
	for sx in [-1.0, 1.0]:
		b(root, Vector3(0.022, h * 0.34, 0.03), Vector3(sx * w * 0.11, h * 0.55, fz + 0.03), "brass", Vector3.ZERO, false)
	b(root, Vector3(0.022, h * 0.22, 0.03), Vector3(0, h * 0.27, fz + 0.03), "brass", Vector3.ZERO, false)

static func _island(root: Node, w: float, d: float, h: float, mat: String) -> void:
	# Local +Z is the seating overhang side.
	b(root, Vector3(w, 0.1, d * 0.74), Vector3(0, 0.05, -d * 0.08), "charcoal-metal")
	b(root, Vector3(w, h - 0.14, d - 0.06), Vector3(0, 0.1 + (h - 0.14) * 0.5, -0.02), mat)
	# Panelled back (kitchen side, local -Z) and end panels.
	_cabinet_fronts(root, w, 0.13, h - 0.05, -d * 0.5 + 0.005, mat, -1, h - 0.15)
	b(root, Vector3(w + 0.06, 0.06, d + 0.24), Vector3(0, h + 0.01, 0.11), "counter-stone")
	# Styled bowl and board on the counter.
	c(root, 0.17, 0.1, 0.085, Vector3(w * 0.16, h + 0.085, 0.04), "ceramic", Vector3.ZERO, 24)
	for i in 3:
		s(root, 0.052, Vector3(w * 0.16 + float(i - 1) * 0.075, h + 0.15, 0.04 + float(i % 2) * 0.045), Vector3(1, 1.08, 1), "leaf", Vector3.ZERO, 10, false)
	b(root, Vector3(0.3, 0.028, 0.2), Vector3(-w * 0.24, h + 0.055, 0.03), "walnut", Vector3(0, 0.25, 0), false)
	c(root, 0.07, 0.06, 0.22, Vector3(-w * 0.05, h + 0.15, -0.06), "bath-tile", Vector3.ZERO, 14)
	for k in 4:
		s(root, 0.085, Vector3(-w * 0.05 + sin(float(k) * 1.7) * 0.09, h + 0.31 + float(k) * 0.028, -0.06 + cos(float(k) * 1.3) * 0.07), Vector3(0.8, 1.1, 0.8), "leaf", Vector3.ZERO, 10, false)

# ---------------------------------------------------------------------------
# Bedrooms and bath
# ---------------------------------------------------------------------------

static func _bed(root: Node, w: float, d: float, h: float, mat: String) -> void:
	b(root, Vector3(w + 0.08, 0.2, d + 0.04), Vector3(0, 0.2, 0), mat)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			c(root, 0.035, 0.045, 0.14, Vector3(sx * (w * 0.5 - 0.08), 0.07, sz * (d * 0.5 - 0.08)), mat, Vector3.ZERO, 8)
	b(root, Vector3(w + 0.14, 1.0, 0.085), Vector3(0, 0.72, -d * 0.5 - 0.02), mat)
	b(root, Vector3(w, 0.25, d - 0.06), Vector3(0, 0.42, 0), "linen-white")
	s(root, 0.5, Vector3(0, 0.56, d * 0.12), Vector3(w + 0.02, 0.22, d * 0.68), "linen-white", Vector3.ZERO, 18)
	# Folded duvet edge and throw.
	b(root, Vector3(w + 0.03, 0.07, 0.2), Vector3(0, 0.57, -d * 0.17), "linen", Vector3.ZERO, false)
	s(root, 0.5, Vector3(w * 0.16, 0.62, d * 0.24), Vector3(w * 0.56, 0.12, d * 0.3), "linen-green", Vector3.ZERO, 14, false)
	for sx in [-1.0, 1.0]:
		s(root, 0.3, Vector3(sx * w * 0.24, 0.61, -d * 0.5 + 0.26), Vector3(w * 0.4, 0.34, 0.6), "linen-white", Vector3(0.1, 0, 0), 14)
		s(root, 0.24, Vector3(sx * w * 0.23, 0.665, -d * 0.5 + 0.3), Vector3(w * 0.31, 0.24, 0.44), "linen", Vector3(0.12, 0, 0), 12, false)

static func _nightstand(root: Node, w: float, d: float, h: float, mat: String) -> void:
	_legs(root, w, d, 0.2, mat, 0.022, 0.06, 0.16)
	b(root, Vector3(w, h - 0.18, d), Vector3(0, 0.14 + (h - 0.18) * 0.5, 0), mat)
	b(root, Vector3(w + 0.015, 0.03, d + 0.015), Vector3(0, h - 0.015, 0), mat)
	b(root, Vector3(w - 0.06, h - 0.26, 0.02), Vector3(0, 0.14 + (h - 0.2) * 0.5, d * 0.5 + 0.008), mat, Vector3.ZERO, false)
	c(root, 0.02, 0.02, 0.025, Vector3(0, 0.14 + (h - 0.2) * 0.5, d * 0.5 + 0.03), "brass", Vector3(PI * 0.5, 0, 0), 10, true, true, false)
	# Small bedside lamp.
	c(root, 0.06, 0.075, 0.025, Vector3(-w * 0.16, h + 0.012, 0), "brass", Vector3.ZERO, 14)
	c(root, 0.014, 0.02, 0.2, Vector3(-w * 0.16, h + 0.13, 0), "brass", Vector3.ZERO, 8)
	c(root, 0.07, 0.11, 0.15, Vector3(-w * 0.16, h + 0.28, 0), "emissive-warm", Vector3.ZERO, 14, true, false, false)
	b(root, Vector3(0.16, 0.025, 0.22), Vector3(w * 0.16, h + 0.042, 0.02), "linen-green", Vector3(0, 0.15, 0), false)

static func _dresser(root: Node, w: float, d: float, h: float, mat: String) -> void:
	_legs(root, w, d, 0.2, mat, 0.025, 0.07, 0.17)
	b(root, Vector3(w, h - 0.19, d), Vector3(0, 0.17 + (h - 0.19) * 0.5, 0), mat)
	b(root, Vector3(w + 0.02, 0.035, d + 0.02), Vector3(0, h - 0.0175, 0), mat)
	var rows := 3
	var rh := (h - 0.24) / float(rows)
	for r in rows:
		var y := 0.19 + rh * (float(r) + 0.5)
		for px in [-1.0, 1.0]:
			b(root, Vector3(w * 0.46, rh - 0.025, 0.022), Vector3(px * w * 0.24, y, d * 0.5 + 0.008), mat, Vector3.ZERO, false)
			c(root, 0.02, 0.02, 0.025, Vector3(px * w * 0.08, y, d * 0.5 + 0.032), "brass", Vector3(PI * 0.5, 0, 0), 10, true, true, false)

static func _wardrobe(root: Node, w: float, d: float, h: float, mat: String) -> void:
	b(root, Vector3(w, 0.08, d * 0.9), Vector3(0, 0.04, -d * 0.05), "charcoal-metal")
	b(root, Vector3(w, h - 0.08, d), Vector3(0, 0.08 + (h - 0.08) * 0.5, 0), mat)
	b(root, Vector3(w + 0.03, 0.045, d + 0.03), Vector3(0, h - 0.0225, 0), mat)
	for px in [-1.0, 1.0]:
		b(root, Vector3(w * 0.485, h - 0.15, 0.025), Vector3(px * w * 0.247, 0.08 + (h - 0.08) * 0.5, d * 0.5 + 0.012), mat, Vector3.ZERO, false)
		b(root, Vector3(0.018, 0.32, 0.03), Vector3(px * 0.055, h * 0.52, d * 0.5 + 0.036), "brass", Vector3.ZERO, false)

static func _bathtub(root: Node, w: float, d: float, h: float) -> void:
	# Rolled-rim look built from a softly rounded body and four porcelain rims.
	s(root, 0.5, Vector3(0, h * 0.48, 0), Vector3(w, h * 1.0, d), "ceramic", Vector3.ZERO, 20)
	b(root, Vector3(w - 0.24, 0.05, d - 0.22), Vector3(0, h * 0.86, 0), "glass", Vector3.ZERO, false)
	for sz in [-1.0, 1.0]:
		s(root, 0.5, Vector3(0, h * 0.94, sz * (d * 0.5 - 0.05)), Vector3(w, 0.13, 0.12), "ceramic", Vector3.ZERO, 14)
	for sx in [-1.0, 1.0]:
		s(root, 0.5, Vector3(sx * (w * 0.5 - 0.05), h * 0.94, 0), Vector3(0.12, 0.13, d), "ceramic", Vector3.ZERO, 14)
	for sx in [-1.0, 1.0]:
		c(root, 0.055, 0.075, 0.09, Vector3(sx * (w * 0.5 - 0.22), 0.045, 0), "brass", Vector3.ZERO, 12)
	# Wall-mounted brass filler at the head end.
	c(root, 0.018, 0.02, 0.34, Vector3(-w * 0.5 + 0.2, h + 0.15, -d * 0.5 + 0.14), "brass", Vector3.ZERO, 10)
	Kit.beam_between(root, Vector3(-w * 0.5 + 0.2, h + 0.31, -d * 0.5 + 0.14), Vector3(-w * 0.5 + 0.36, h + 0.31, -d * 0.5 + 0.14), 0.016, "brass", "", false, "none", "", false, 8)

static func _toilet(root: Node, w: float, d: float, h: float) -> void:
	c(root, 0.14, 0.19, 0.3, Vector3(0, 0.15, -0.03), "ceramic", Vector3.ZERO, 16)
	s(root, 0.5, Vector3(0, 0.34, 0.04), Vector3(w * 1.02, 0.42, d * 0.86), "ceramic", Vector3.ZERO, 18)
	s(root, 0.5, Vector3(0, 0.43, 0.07), Vector3(w * 1.0, 0.075, d * 0.82), "ceramic", Vector3.ZERO, 18)
	b(root, Vector3(w, h * 0.44, 0.17), Vector3(0, 0.3 + h * 0.2, -d * 0.5 + 0.09), "ceramic")
	b(root, Vector3(w * 0.86, 0.025, 0.15), Vector3(0, h * 0.54, -d * 0.5 + 0.09), "ceramic")
	c(root, 0.035, 0.035, 0.02, Vector3(0, h * 0.54 + 0.018, -d * 0.5 + 0.09), "brass", Vector3.ZERO, 12, true, true, false)

static func _vanity(root: Node, w: float, d: float, h: float, mat: String) -> void:
	b(root, Vector3(w - 0.05, 0.12, d * 0.74), Vector3(0, h - 0.28, -d * 0.07), "charcoal-metal")
	b(root, Vector3(w, h - 0.28, d - 0.05), Vector3(0, 0.1 + (h - 0.33) * 0.5, -0.025), mat)
	_cabinet_fronts(root, w, 0.11, h - 0.2, d * 0.5 - 0.035, mat, 2, h - 0.27)
	b(root, Vector3(w + 0.03, 0.045, d + 0.025), Vector3(0, h - 0.02, 0.01), "counter-stone")
	c(root, 0.19, 0.15, 0.11, Vector3(0, h + 0.06, 0.02), "ceramic", Vector3.ZERO, 20)
	c(root, 0.15, 0.12, 0.02, Vector3(0, h + 0.11, 0.02), "smoked-metal", Vector3.ZERO, 18, true, true, false)
	c(root, 0.016, 0.02, 0.26, Vector3(0, h + 0.155, -d * 0.31), "brass", Vector3.ZERO, 10)
	Kit.beam_between(root, Vector3(0, h + 0.285, -d * 0.31), Vector3(0, h + 0.285, -d * 0.06), 0.014, "brass", "", false, "none", "", false, 8)
	# Mirror and warm wall light on the back (-Z) wall.
	b(root, Vector3(w * 0.86, 0.82, 0.035), Vector3(0, 1.5, -d * 0.5 - 0.02), "smoked-metal")
	b(root, Vector3(w * 0.78, 0.74, 0.02), Vector3(0, 1.5, -d * 0.5 + 0.005), "glass", Vector3.ZERO, false)
	b(root, Vector3(w * 0.5, 0.035, 0.07), Vector3(0, 1.98, -d * 0.5 + 0.03), "emissive-warm", Vector3.ZERO, false)
	c(root, 0.04, 0.04, 0.1, Vector3(w * 0.28, h + 0.13, 0.02), "bath-tile", Vector3.ZERO, 12)

# ---------------------------------------------------------------------------
# Soft objects, lighting and planting
# ---------------------------------------------------------------------------

static func _rug(root: Node, w: float, d: float, mat: String) -> void:
	b(root, Vector3(w, 0.012, d), Vector3(0, 0.006, 0), mat, Vector3.ZERO, false)
	b(root, Vector3(w - 0.16, 0.004, d - 0.16), Vector3(0, 0.014, 0), "linen", Vector3.ZERO, false)
	b(root, Vector3(w - 0.34, 0.004, d - 0.34), Vector3(0, 0.017, 0), mat, Vector3.ZERO, false)
	for sx in [-1.0, 1.0]:
		b(root, Vector3(0.035, 0.006, d * 0.86), Vector3(sx * (w * 0.5 - 0.2), 0.016, 0), "linen-green", Vector3.ZERO, false)

static func _plant(root: Node, w: float, d: float, h: float, mat: String) -> void:
	var pot_r := w * 0.34
	c(root, pot_r, pot_r * 0.74, 0.4 if h > 1.0 else 0.3, Vector3(0, 0.2 if h > 1.0 else 0.15, 0), mat, Vector3.ZERO, 20)
	c(root, pot_r * 0.9, pot_r * 0.9, 0.03, Vector3(0, (0.4 if h > 1.0 else 0.3) + 0.004, 0), "soil", Vector3.ZERO, 18, true, false, false)
	var trunk_top := h * 0.6
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	c(root, 0.03, 0.042, trunk_top - (0.38 if h > 1.0 else 0.28), Vector3(0, (0.38 if h > 1.0 else 0.28) + (trunk_top - (0.38 if h > 1.0 else 0.28)) * 0.5, 0), "bark", Vector3.ZERO, 8)
	var count := 12 if h > 1.2 else 8
	for i in count:
		var ang := float(i) * 2.399 + rng.randf_range(-0.3, 0.3)
		var rad := w * rng.randf_range(0.16, 0.42)
		var yy := lerpf(trunk_top * 0.72, h * 0.96, rng.randf())
		var pos := Vector3(cos(ang) * rad, yy, sin(ang) * rad)
		var sc := Vector3(rng.randf_range(0.7, 1.15), rng.randf_range(0.32, 0.52), rng.randf_range(0.7, 1.15))
		s(root, w * 0.22, pos, sc, "leaf", Vector3(rng.randf_range(-0.4, 0.4), ang, rng.randf_range(-0.4, 0.4)), 10)
		Kit.beam_between(root, Vector3(0, yy - 0.12, 0), pos * 0.8, 0.008, "bark", "", false, "none", "", false, 5, false)

static func _decor(root: Node, w: float, d: float, h: float, mat: String) -> void:
	c(root, w * 0.5, w * 0.32, h * 0.75, Vector3(0, h * 0.375, 0), mat, Vector3.ZERO, 24)
	c(root, w * 0.43, w * 0.43, 0.008, Vector3(0, h * 0.76, 0), "walnut", Vector3.ZERO, 24, true, true, false)
	for i in 4:
		var ang := float(i) * 1.6 + 0.4
		var p := Vector3(cos(ang) * w * 0.18, h * 0.86 + float(i % 2) * 0.025, sin(ang) * w * 0.16)
		s(root, 0.06, p, Vector3(1.0, 1.15, 1.0), "leaf", Vector3(0.2, ang, 0.15), 10, false)
		Kit.beam_between(root, p + Vector3(0, 0.055, 0), p + Vector3(0.02, 0.12, 0.01), 0.006, "bark", "", false, "none", "", false, 5, false)

static func _floor_lamp(root: Node, w: float, d: float, h: float, mat: String) -> void:
	c(root, w * 0.4, w * 0.42, 0.028, Vector3(0, 0.014, 0), mat, Vector3.ZERO, 24)
	c(root, 0.016, 0.02, h - 0.3, Vector3(0, (h - 0.3) * 0.5 + 0.02, 0), mat, Vector3.ZERO, 10)
	c(root, 0.11, w * 0.48, 0.28, Vector3(0, h - 0.14, 0), mat, Vector3.ZERO, 24, true, false)
	c(root, w * 0.44, w * 0.44, 0.012, Vector3(0, h - 0.27, 0), "emissive-warm", Vector3.ZERO, 24, false, false, false)
	s(root, 0.055, Vector3(0, h - 0.22, 0), Vector3(1, 1.2, 1), "emissive-warm", Vector3.ZERO, 10, false)

static func _pendant(root: Node, w: float, d: float, h: float, mat: String, ceiling_local: float) -> void:
	# Local y=0 is the shade's lower rim; the cord rises to the ceiling.
	c(root, 0.05, w * 0.5, h, Vector3(0, h * 0.5, 0), mat, Vector3.ZERO, 24, true, false)
	c(root, 0.055, 0.055, 0.035, Vector3(0, h + 0.008, 0), mat, Vector3.ZERO, 20)
	c(root, w * 0.42, w * 0.42, 0.012, Vector3(0, 0.035, 0), "emissive-warm", Vector3.ZERO, 24, true, true, false)
	s(root, 0.062, Vector3(0, 0.12, 0), Vector3(1.0, 1.2, 1.0), "emissive-warm", Vector3.ZERO, 10, false)
	var top_y: float = maxf(h + 0.05, ceiling_local)
	c(root, 0.007, 0.007, top_y - h, Vector3(0, (top_y + h) * 0.5, 0), "charcoal-metal", Vector3.ZERO, 6, true, true, false)
	c(root, 0.065, 0.065, 0.025, Vector3(0, top_y - 0.012, 0), mat, Vector3.ZERO, 16, true, true, false)
