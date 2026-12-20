extends RefCounted
class_name HWBuildBatch
## Shared MultiMesh batching for repeated structure members (studs, plates, joists, rafters,
## seams, rails). One batch node carries a single material/layer/roof/cast/kind/id/pickable
## signature, so scene_view can still clip, ghost, isolate and fade the whole batch per node
## through its per-instance shader uniforms.
##
## Every instance uses a shared unit BoxMesh and a transform of basis = rotation * scale(size),
## origin = position, which reproduces HWMeshKit.box(size, pos, mat, layer, roof, kind, id, ...).
## Transforms are written straight into the MultiMesh buffer through
## RenderingServer.multimesh_set_buffer() (12 floats per instance, row-major 3x4:
## [x_axis.x, y_axis.x, z_axis.x, origin.x, x_axis.y, y_axis.y, z_axis.y, origin.y,
##  x_axis.z, y_axis.z, z_axis.z, origin.z]). Batches are never pickable by default.

const Kit = preload("res://src/art/mesh_kit.gd")
const Mats = preload("res://src/scene/materials.gd")

static var _unit_box: BoxMesh = null

static func unit_box() -> BoxMesh:
	if _unit_box == null:
		_unit_box = BoxMesh.new()
		_unit_box.size = Vector3.ONE
	return _unit_box

static func box_transform(size: Vector3, pos: Vector3, rot: Vector3 = Vector3.ZERO) -> Transform3D:
	var basis: Basis = Basis.from_euler(rot) * Basis.from_scale(size)
	return Transform3D(basis, pos)

static func add(batches: Dictionary, mat_id: String, layer: String, roof: bool, cast_shadow: bool, tf: Transform3D, kind: String = "none", id: String = "", pickable: bool = false) -> void:
	var key: String = "%s|%s|%s|%s|%s|%s|%s" % [mat_id, layer, str(roof), str(cast_shadow), kind, id, str(pickable)]
	var b: Dictionary = batches.get(key, {})
	if b.is_empty():
		b = {
			"mat": mat_id, "layer": layer, "roof": roof, "cast": cast_shadow,
			"kind": kind, "id": id, "pickable": pickable, "transforms": [],
		}
		batches[key] = b
	(b["transforms"] as Array).append(tf)

static func flush(parent: Node3D, batches: Dictionary, name_prefix: String = "Batch") -> Array:
	var keys: Array = batches.keys()
	keys.sort()
	var out: Array = []
	var n: int = 0
	for key_v in keys:
		var b: Dictionary = batches[key_v]
		var node: MultiMeshInstance3D = emit(
			parent, "%s_%d" % [name_prefix, n], b["transforms"], str(b["mat"]), str(b["layer"]),
			bool(b["roof"]), bool(b["cast"]), str(b["kind"]), str(b["id"]), bool(b["pickable"])
		)
		if node != null:
			out.append(node)
			n += 1
	batches.clear()
	return out

static func emit(parent: Node3D, node_name: String, transforms: Array, mat_id: String, layer: String, roof: bool, cast_shadow: bool, kind: String = "none", id: String = "", pickable: bool = false) -> MultiMeshInstance3D:
	if transforms.is_empty():
		return null
	var count: int = transforms.size()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = false
	mm.use_custom_data = false
	mm.mesh = unit_box()
	mm.instance_count = count
	var buf := PackedFloat32Array()
	buf.resize(count * 12)
	var i: int = 0
	for tv in transforms:
		var tf: Transform3D = tv
		var basis: Basis = tf.basis
		var origin: Vector3 = tf.origin
		var k: int = i * 12
		buf[k + 0] = basis.x.x
		buf[k + 1] = basis.y.x
		buf[k + 2] = basis.z.x
		buf[k + 3] = origin.x
		buf[k + 4] = basis.x.y
		buf[k + 5] = basis.y.y
		buf[k + 6] = basis.z.y
		buf[k + 7] = origin.y
		buf[k + 8] = basis.x.z
		buf[k + 9] = basis.y.z
		buf[k + 10] = basis.z.z
		buf[k + 11] = origin.z
		i += 1
	RenderingServer.multimesh_set_buffer(mm.get_rid(), buf)
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = Mats.get_material(mat_id)
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	Kit.tag(mmi, layer, roof, kind, id, pickable)
	parent.add_child(mmi)
	return mmi
