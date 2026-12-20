extends RefCounted
class_name HWDeckBuilder
## Deck builder for one level: deck surface (pickable box), rim beams, joists, posts, railings and
## steps. Repeated non-pickable members are batched through HWBuildBatch and logged as lumber
## members; pickable parts (deck surface, top rails, rail posts, caps, step treads) stay
## individual MeshInstance3D nodes with the deck id.
##
## Interface: static func build(container: Node3D, project: Dictionary, level_id: String,
##   level: Dictionary, opts: Dictionary = {}) -> {members: Array, missing: Array}

const Schema = preload("res://src/core/schema.gd")
const Kit = preload("res://src/art/mesh_kit.gd")
const Batch = preload("res://src/scene/builders/build_batch.gd")
const Log = preload("res://src/scene/builders/member_log.gd")
const FoundationBuilder = preload("res://src/scene/builders/foundation_builder.gd")

const LYR_FINISHES := "finishes"
const LYR_FRAMING := "framing"
const MAT_TIMBER := "timber-frame"

static func build(container: Node3D, project: Dictionary, level_id: String, level: Dictionary, opts: Dictionary = {}) -> Dictionary:
	var members: Array = []
	var missing: Array = []
	var preview: bool = bool(opts.get("preview", false))
	var batches: Dictionary = {}
	for d in project.get("decks", []):
		if Schema.entity_level_id(project, "decks", d) != level_id:
			continue
		var did := str(d.get("id", "deck-main"))
		var poly: Array = d.get("polygon", [])
		if poly.size() < 3:
			continue
		var b: Rect2 = FoundationBuilder.poly_bounds(poly)
		var elev: float = float(d.get("elevation", Schema.DECK_Y))
		var thick: float = float(d.get("thickness", 0.14))
		var mat := str(d.get("material", "deck-wood"))
		var cx: float = b.get_center().x
		var cz: float = b.get_center().y
		# Deck surface (pickable).
		Kit.box(container, Vector3(b.size.x, thick, b.size.y), Vector3(cx, elev - thick * 0.5, cz), mat, LYR_FINISHES, false, "deck", did, true)
		if preview:
			continue
		# Rim beams.
		for side in [-1.0, 1.0]:
			var rim1 := Vector3(b.size.x + 0.06, 0.17, 0.075)
			var rim1_pos := Vector3(cx, elev - thick - 0.085, cz + float(side) * (b.size.y * 0.5 - 0.04))
			Batch.add(batches, MAT_TIMBER, LYR_FRAMING, false, true, Batch.box_transform(rim1, rim1_pos))
			members.append(Log.lumber("deck_rim:%s:%s:%s" % [level_id, did, "n" if float(side) < 0.0 else "s"], "rim", "2x8", rim1.x, level_id, "deck", LYR_FRAMING, false))
			var rim2 := Vector3(0.075, 0.17, b.size.y + 0.06)
			var rim2_pos := Vector3(cx + float(side) * (b.size.x * 0.5 - 0.04), elev - thick - 0.085, cz)
			Batch.add(batches, MAT_TIMBER, LYR_FRAMING, false, true, Batch.box_transform(rim2, rim2_pos))
			members.append(Log.lumber("deck_rim:%s:%s:%s" % [level_id, did, "w" if float(side) < 0.0 else "e"], "rim", "2x8", rim2.z, level_id, "deck", LYR_FRAMING, false))
		# Joists.
		var joist_count: int = int(floor((b.size.x - 0.24) / 0.46))
		var joist_len: float = b.size.y - 0.08
		for i in joist_count + 1:
			var jx: float = b.position.x + 0.16 + float(i) * ((b.size.x - 0.32) / float(maxi(1, joist_count)))
			Batch.add(batches, MAT_TIMBER, LYR_FRAMING, false, true, Batch.box_transform(Vector3(0.05, 0.15, joist_len), Vector3(jx, elev - thick - 0.08, cz)))
			members.append(Log.lumber("deck_joist:%s:%s:%d" % [level_id, did, i], "joist", "2x6", joist_len, level_id, "deck", LYR_FRAMING, false))
		# Posts from piers up to the deck frame.
		var p_idx: int = 0
		for px in [b.position.x + 0.34, cx, b.end.x - 0.34]:
			for pz in [b.position.y + 0.38, b.end.y - 0.34]:
				var ph: float = elev - thick - 0.2
				if ph > 0.04:
					Batch.add(batches, MAT_TIMBER, LYR_FRAMING, false, true, Batch.box_transform(Vector3(0.13, ph, 0.13), Vector3(float(px), 0.2 + ph * 0.5, float(pz))))
					members.append(Log.lumber("deck_post:%s:%s:%d" % [level_id, did, p_idx], "post", "6x6", ph, level_id, "deck", LYR_FRAMING, false))
					p_idx += 1
		# Railing segments (the steps gap is already excluded by the project railings).
		for rail in d.get("railings", []):
			var ra := Vector2(float(rail["a"][0]), float(rail["a"][1]))
			var rb := Vector2(float(rail["b"][0]), float(rail["b"][1]))
			var seg: Vector2 = rb - ra
			var length: float = seg.length()
			if length < 0.2:
				continue
			var dir2: Vector2 = seg / length
			var along_x: bool = absf(dir2.x) > 0.5
			var mid: Vector2 = (ra + rb) * 0.5
			# Top rail (pickable).
			Kit.box(container, Vector3(length, 0.06, 0.105) if along_x else Vector3(0.105, 0.06, length), Vector3(mid.x, elev + 1.02, mid.y), "cedar-dark", LYR_FINISHES, false, "deck", did, true)
			# Bottom rail and slender cable rails (batched metal overlays, not lumber).
			Batch.add(batches, "charcoal-metal", LYR_FINISHES, false, true, Batch.box_transform(
				Vector3(length, 0.045, 0.07) if along_x else Vector3(0.07, 0.045, length),
				Vector3(mid.x, elev + 0.12, mid.y)))
			for ci in 4:
				var cy: float = elev + 0.28 + float(ci) * 0.17
				Batch.add(batches, "charcoal-metal", LYR_FINISHES, false, false, Batch.box_transform(
					Vector3(length, 0.017, 0.017) if along_x else Vector3(0.017, 0.017, length),
					Vector3(mid.x, cy, mid.y)))
			var posts: int = maxi(2, int(ceil(length / 1.65)) + 1)
			for i in posts:
				var t: float = float(i) / float(posts - 1)
				var p: Vector2 = ra.lerp(rb, t)
				Kit.box(container, Vector3(0.095, 1.05, 0.095), Vector3(p.x, elev + 0.525, p.y), "cedar-dark", LYR_FINISHES, false, "deck", did, true)
				Kit.box(container, Vector3(0.115, 0.035, 0.115), Vector3(p.x, elev + 1.065, p.y), "charcoal-metal", LYR_FINISHES, false, "deck", did, true, Vector3.ZERO, false)
		# Steps.
		var st: Dictionary = d.get("steps", {})
		if not st.is_empty():
			var count: int = int(st.get("count", 3))
			var depth: float = float(st.get("depth", 0.32))
			var sw: float = float(st.get("width", 1.8))
			var sx: float = float(st.get("x", cx))
			var sz: float = float(st.get("z", b.end.y))
			var riser_len: float = sw - 0.12
			for i in count:
				var top: float = elev * (1.0 - float(i + 1) / float(count + 1))
				# Step tread (pickable).
				Kit.box(container, Vector3(sw, 0.06, depth + 0.02), Vector3(sx, top - 0.03, sz + depth * (float(i) + 0.5)), mat, LYR_FINISHES, false, "deck", did, true)
				# Riser board.
				Batch.add(batches, MAT_TIMBER, LYR_FRAMING, false, true, Batch.box_transform(Vector3(riser_len, 0.12, 0.05), Vector3(sx, top - 0.12, sz + depth * (float(i) + 0.92))))
				members.append(Log.lumber("deck_riser:%s:%s:%d" % [level_id, did, i], "riser_board", "2x4", riser_len, level_id, "deck", LYR_FRAMING, false))
			var total_depth: float = float(count) * depth
			var stringer_len: float = sqrt(total_depth * total_depth + elev * elev)
			var ang: float = atan2(elev, total_depth)
			var s_idx: int = 0
			for sxx in [-1.0, 1.0]:
				Batch.add(batches, MAT_TIMBER, LYR_FRAMING, false, true, Batch.box_transform(
					Vector3(0.065, 0.2, stringer_len),
					Vector3(sx + float(sxx) * (sw * 0.5 - 0.16), elev * 0.5 - 0.15, sz + total_depth * 0.5),
					Vector3(ang, 0.0, 0.0)))
				members.append(Log.lumber("deck_stringer:%s:%s:%d" % [level_id, did, s_idx], "stringer", "2x8", stringer_len, level_id, "deck", LYR_FRAMING, false))
				s_idx += 1
	Batch.flush(container, batches, "DeckBatch")
	return {"members": members, "missing": missing}
