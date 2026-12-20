extends RefCounted
class_name HWMeshKit
## Small procedural mesh helpers shared by the cabin, furniture and woodland builders.

const Mats = preload("res://src/scene/materials.gd")

static func tag(node: Node, layer: String, roof: bool, kind: String, id: String, pickable: bool) -> void:
	if node is GeometryInstance3D:
		node.set_meta("hw_layer", layer)
		node.set_meta("hw_roof", roof)
		node.set_meta("hw_kind", kind)
		node.set_meta("hw_id", id)
		node.set_meta("hw_pickable", pickable)

static func box(parent: Node, size: Vector3, pos: Vector3, mat_id: String, layer: String = "", roof: bool = false, kind: String = "none", id: String = "", pickable: bool = false, rot: Vector3 = Vector3.ZERO, cast_shadow: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	mi.mesh = m
	mi.material_override = Mats.get_material(mat_id)
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if layer != "":
		tag(mi, layer, roof, kind, id, pickable)
	parent.add_child(mi)
	return mi

static func cyl(parent: Node, r_top: float, r_bottom: float, height: float, pos: Vector3, mat_id: String, layer: String = "", roof: bool = false, kind: String = "none", id: String = "", pickable: bool = false, rot: Vector3 = Vector3.ZERO, segments: int = 12, cap_top: bool = true, cap_bottom: bool = true, cast_shadow: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := CylinderMesh.new()
	m.top_radius = r_top
	m.bottom_radius = r_bottom
	m.height = height
	m.radial_segments = segments
	m.rings = 1
	m.cap_top = cap_top
	m.cap_bottom = cap_bottom
	mi.mesh = m
	mi.material_override = Mats.get_material(mat_id)
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if layer != "":
		tag(mi, layer, roof, kind, id, pickable)
	parent.add_child(mi)
	return mi

static func sphere(parent: Node, radius: float, pos: Vector3, scale: Vector3, mat_id: String, layer: String = "", roof: bool = false, kind: String = "none", id: String = "", pickable: bool = false, segments: int = 12, rot: Vector3 = Vector3.ZERO, cast_shadow: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := SphereMesh.new()
	m.radius = radius
	m.height = radius * 2.0
	m.radial_segments = segments
	m.rings = maxi(4, segments / 2)
	mi.mesh = m
	mi.material_override = Mats.get_material(mat_id)
	mi.position = pos
	mi.scale = scale
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if layer != "":
		tag(mi, layer, roof, kind, id, pickable)
	parent.add_child(mi)
	return mi

static func beam_between(parent: Node, p0: Vector3, p1: Vector3, radius: float, mat_id: String, layer: String = "", roof: bool = false, kind: String = "none", id: String = "", pickable: bool = false, segments: int = 8, cast_shadow: bool = true) -> MeshInstance3D:
	## Cylinder aligned between two world points (used for pipes, cords, rods and cables).
	var d := p1 - p0
	var length := d.length()
	if length < 0.0001:
		return null
	var mi := MeshInstance3D.new()
	var m := CylinderMesh.new()
	m.top_radius = radius
	m.bottom_radius = radius
	m.height = length
	m.radial_segments = segments
	m.rings = 1
	mi.mesh = m
	mi.material_override = Mats.get_material(mat_id)
	mi.transform = Transform3D(Basis(Quaternion(Vector3.UP, d.normalized())), (p0 + p1) * 0.5)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if layer != "":
		tag(mi, layer, roof, kind, id, pickable)
	parent.add_child(mi)
	return mi

static func multimesh(parent: Node, mesh: Mesh, transforms: Array, mat_id: String, layer: String, roof: bool = false, kind: String = "none", id: String = "", pickable: bool = false, cast_shadow: bool = true) -> MultiMeshInstance3D:
	if transforms.is_empty():
		return null
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = false
	mm.use_custom_data = false
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = Mats.get_material(mat_id)
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tag(mmi, layer, roof, kind, id, pickable)
	parent.add_child(mmi)
	return mmi

static func tris_mesh(parent: Node, verts: PackedVector3Array, normals: PackedVector3Array, mat_id: String, layer: String, roof: bool, kind: String, id: String, pickable: bool, cast_shadow: bool = true) -> MeshInstance3D:
	if verts.is_empty():
		return null
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.mesh = am
	mi.material_override = Mats.get_material(mat_id)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tag(mi, layer, roof, kind, id, pickable)
	parent.add_child(mi)
	return mi

static func prism_along_x(parent: Node, poly_zy: PackedVector2Array, x_center: float, thickness: float, mat_id: String, layer: String, roof: bool, kind: String, id: String, pickable: bool, cast_shadow: bool = true) -> MeshInstance3D:
	## Extrudes a 2D polygon in (z, y) by thickness along X, centred on x_center. Both faces are built.
	var indices := Geometry2D.triangulate_polygon(poly_zy)
	if indices.is_empty():
		return null
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var x0 := x_center - thickness * 0.5
	var x1 := x_center + thickness * 0.5
	for side in [x0, x1]:
		var n := Vector3(-1, 0, 0) if side == x0 else Vector3(1, 0, 0)
		for i in range(0, indices.size(), 3):
			var a: Vector2 = poly_zy[indices[i]]
			var b: Vector2 = poly_zy[indices[i + 1]]
			var c: Vector2 = poly_zy[indices[i + 2]]
			if side == x0:
				verts.append_array(PackedVector3Array([Vector3(side, a.y, a.x), Vector3(side, c.y, c.x), Vector3(side, b.y, b.x)]))
			else:
				verts.append_array(PackedVector3Array([Vector3(side, a.y, a.x), Vector3(side, b.y, b.x), Vector3(side, c.y, c.x)]))
			normals.append_array(PackedVector3Array([n, n, n]))
	return tris_mesh(parent, verts, normals, mat_id, layer, roof, kind, id, pickable, cast_shadow)
