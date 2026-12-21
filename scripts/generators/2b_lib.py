"""Shared deterministic builder helpers for Wave 2B house templates.

Wall coordinates are wall centre lines in metres (x east, z south). Rotations are stored in
radians. Furniture convention: origin at footprint centre, front faces local +Z, back at local -Z.
"""
import json
import math
import os

ROT_DEG = {"N": 0.0, "E": 90.0, "W": -90.0, "S": 180.0}
SQFT_PER_M2 = 10.763910416709722


def r2(v):
    return round(float(v) + 0.0, 4)


class Project:
    def __init__(self, pid, name, subtitle, description, style, theme, env_preset,
                 footprint_label=""):
        self.p = {
            "schemaVersion": 2,
            "id": pid,
            "name": name,
            "subtitle": subtitle,
            "description": description,
            "displayUnits": "imperial",
            "builtIn": True,
            "style": style,
            "footprintLabel": footprint_label,
            "materialTheme": theme,
            "environmentPreset": env_preset,
            "levels": [],
            "walls": [],
            "openings": [],
            "rooms": [],
            "furniture": [],
            "decks": [],
            "roofs": [],
            "stairs": [],
            "mepNodes": [],
            "mepRuns": [],
            "underlays": [],
            "cameras": [],
            "defaultCameraId": "cam-approach",
            "planCameraId": "cam-plan",
            "site": {},
        }
        self._seq = {}

    # ------------------------------------------------------------------ levels
    def level(self, lid, name, elevation_mm=300, ceiling_mm=2700, foundation="slab-on-grade"):
        self.p["levels"].append({
            "id": lid, "name": name, "elevation_mm": elevation_mm,
            "ceiling_height_mm": ceiling_mm, "floor_thickness_mm": 300,
            "foundation_type": foundation,
        })
        return {"id": lid, "elev": elevation_mm / 1000.0, "ceil": ceiling_mm / 1000.0}

    def _id(self, prefix, uid):
        if uid:
            return uid
        self._seq[prefix] = self._seq.get(prefix, 0) + 1
        return "%s-%d" % (prefix, self._seq[prefix])

    # ------------------------------------------------------------------- walls
    def wall(self, lid, a, b, thickness=0.12, kind="interior", ext="plaster", inn="plaster",
             height=3.0, name=None, uid=None, accent=None):
        wid = self._id("w", uid)
        w = {
            "id": wid, "name": name or wid,
            "a": [r2(a[0]), r2(a[1])], "b": [r2(b[0]), r2(b[1])],
            "thickness": thickness, "height": height, "kind": kind,
            "exteriorMaterial": ext, "interiorMaterial": inn,
            "levelId": lid, "entityType": "Wall",
        }
        if accent is not None:
            w["accent"] = accent
        self.p["walls"].append(w)
        return wid

    def ext_rect(self, lid, x0, z0, x1, z1, height=3.0, ext="cedar", inn="plaster",
                 thickness=0.22, prefix=""):
        """Closed rectangular exterior loop. Returns dict of wall ids n/e/s/w."""
        n = self.wall(lid, (x0, z0), (x1, z0), thickness, "exterior", ext, inn, height,
                      prefix + " north wall", prefix + "w-north")
        e = self.wall(lid, (x1, z0), (x1, z1), thickness, "exterior", ext, inn, height,
                      prefix + " east wall", prefix + "w-east")
        s = self.wall(lid, (x0, z1), (x1, z1), thickness, "exterior", ext, inn, height,
                      prefix + " south wall", prefix + "w-south")
        w = self.wall(lid, (x0, z0), (x0, z1), thickness, "exterior", ext, inn, height,
                      prefix + " west wall", prefix + "w-west")
        return {"n": n, "e": e, "s": s, "w": w}

    def wall_of(self, wid):
        for w in self.p["walls"]:
            if w["id"] == wid:
                return w
        raise KeyError(wid)

    # ---------------------------------------------------------------- openings
    def opening(self, wall_id, kind, width, height, sill, at=None, offset=None, label=None,
                **extra):
        w = self.wall_of(wall_id)
        ax, az = w["a"]
        bx, bz = w["b"]
        if offset is None:
            if at is None:
                raise ValueError("opening needs at or offset")
            if abs(bz - az) < 1e-6:
                sign = 1.0 if bx > ax else -1.0
                offset = (at - ax) * sign
            else:
                sign = 1.0 if bz > az else -1.0
                offset = (at - az) * sign
        oid = self._id("o", extra.pop("uid", None))
        ent = "Window" if kind == "window" else ("Opening" if kind == "opening" else "Door")
        o = {
            "id": oid, "wallId": wall_id, "kind": kind, "offset": r2(offset),
            "width": width, "height": height, "sill": sill,
            "label": label or oid, "entityType": ent,
        }
        for k, v in extra.items():
            o[k] = v
        self.p["openings"].append(o)
        return oid

    def door(self, wall_id, at, width=0.9, height=2.1, sill=0.0, label=None, **extra):
        return self.opening(wall_id, "door", width, height, sill, at=at, label=label, **extra)

    def window(self, wall_id, at, width=1.2, height=1.2, sill=0.8, label=None, **extra):
        return self.opening(wall_id, "window", width, height, sill, at=at, label=label, **extra)

    def slider(self, wall_id, at, width=2.4, height=2.3, sill=0.03, label=None, **extra):
        return self.opening(wall_id, "slider", width, height, sill, at=at, label=label, **extra)

    def gap(self, wall_id, at, width=1.2, height=2.2, label=None, **extra):
        return self.opening(wall_id, "opening", width, height, 0.0, at=at, label=label, **extra)

    # ------------------------------------------------------------------- rooms
    def room(self, lid, name, seed, floor="oak-floor", uid=None):
        rid = self._id("room", uid)
        self.p["rooms"].append({
            "id": rid, "name": name, "seed": [r2(seed[0]), r2(seed[1])],
            "floorMaterial": floor, "levelId": lid, "entityType": "Space",
        })
        return rid

    # --------------------------------------------------------------- furniture
    def put(self, lid, type_id, name, x, z, rot=0.0, w=None, d=None, h=None,
            mat="oak-furniture", uid=None, elevation=0.0, collision=None, variant=None, **extra):
        fid = self._id("f", uid)
        if isinstance(rot, str):
            rot = ROT_DEG[rot]
        item = {
            "id": fid, "type": type_id, "name": name,
            "position": [r2(x), r2(z)], "rotation": r2(math.radians(rot)),
            "width": w, "depth": d, "height": h, "material": mat,
            "elevation": elevation, "levelId": lid, "entityType": "Furniture",
        }
        if collision is not None:
            item["collision"] = collision
        if variant is not None:
            item["variant"] = variant
        for k, v in extra.items():
            item[k] = v
        self.p["furniture"].append(item)
        return fid

    def put_against(self, lid, side, wall_coord, at, type_id, name, w, d, h, mat, rot=None,
                    thickness=0.12, gap=0.03, **kw):
        """Place an item whose back (-Z local) sits against a wall.

        side N: wall runs along x at z=wall_coord, item sits south of it (rot 0).
        side S: item sits north of the wall (rot 180).
        side W: wall runs along z at x=wall_coord, item sits east of it (rot 90).
        side E: item sits west of it (rot -90).
        `at` is the coordinate along the wall (x for N/S, z for W/E).
        """
        if rot is None:
            rot = {"N": 0.0, "S": 180.0, "W": 90.0, "E": -90.0}[side]
        if side == "N":
            x, z = at, wall_coord + thickness * 0.5 + d * 0.5 + gap
        elif side == "S":
            x, z = at, wall_coord - thickness * 0.5 - d * 0.5 - gap
        elif side == "W":
            x, z = wall_coord + thickness * 0.5 + d * 0.5 + gap, at
        else:
            x, z = wall_coord - thickness * 0.5 - d * 0.5 - gap, at
        return self.put(lid, type_id, name, x, z, rot, w, d, h, mat, **kw)

    # ------------------------------------------------------------------- decks
    def deck(self, lid, name, polygon, elevation=0.26, thickness=0.14, material="deck-wood",
             railings=None, steps=None, uid=None):
        did = self._id("deck", uid)
        d = {
            "id": did, "name": name,
            "polygon": [[r2(p[0]), r2(p[1])] for p in polygon],
            "elevation": elevation, "thickness": thickness, "material": material,
            "railings": [{"a": [r2(r[0][0]), r2(r[0][1])], "b": [r2(r[1][0]), r2(r[1][1])]}
                         for r in (railings or [])],
            "levelId": lid, "entityType": "Slab",
        }
        if steps:
            d["steps"] = steps
        self.p["decks"].append(d)
        return did

    # ------------------------------------------------------------------- roofs
    def gable(self, lid, uid, footprint, elevation, wall_height=3.0, ridge_axis="x",
              pitch=0.5, overhang=0.62, gable_overhang=0.46, material="standing-seam",
              fascia="charcoal-metal", soffit="cedar", base_height=None, ridge_height=None):
        x0, z0, x1, z1 = footprint
        half = (z1 - z0) * 0.5 if ridge_axis == "x" else (x1 - x0) * 0.5
        base = base_height if base_height is not None else elevation + wall_height
        ridge = ridge_height if ridge_height is not None else base + pitch * half
        rec = {
            "id": uid, "type": "gable", "ridgeAxis": ridge_axis,
            "baseHeight": r2(base), "ridgeHeight": r2(ridge),
            "overhang": overhang, "gableOverhang": gable_overhang, "thickness": 0.16,
            "material": material, "fasciaMaterial": fascia, "soffitMaterial": soffit,
            "footprint": [r2(x0), r2(z0), r2(x1), r2(z1)],
            "levelId": lid, "entityType": "Roof",
        }
        self.p["roofs"].append(rec)
        return rec

    def stair(self, lid, uid, position, rotation_deg, rise, risers, treads, run,
              width=1.0, direction="up", name="Stair"):
        rec = {
            "id": uid, "name": name, "entityType": "Stair", "levelId": lid,
            "kind": "straight",
            "position": [r2(position[0]), r2(position[1])],
            "rotation": r2(math.radians(rotation_deg)),
            "width": width, "run": r2(run), "rise": r2(rise),
            "risers": risers, "treads": treads,
            "tread_depth": r2(run / treads), "rise_height": r2(rise / risers),
            "direction": direction,
            "landing": {"enabled": False, "width": width, "depth": 1.0},
            "well": {"enabled": False, "width": 0.0},
            "handrails": True, "stringers": 2, "turn": 1,
        }
        self.p["stairs"].append(rec)
        return rec

    # ----------------------------------------------------------------- cameras
    def camera(self, cid, name, pos, target, fov, mode="orbit", lighting="golden",
               tags=None, purpose=""):
        self.p["cameras"].append({
            "id": cid, "name": name, "purpose": purpose or name,
            "position": [float(v) for v in pos], "target": [float(v) for v in target],
            "fov": fov, "mode": mode, "lighting": lighting,
            "tags": list(tags or []),
        })

    def site(self, radius=46.0, clearing=14.0, trees=32, seed=23, path=None):
        s = {"radius": radius, "clearingRadius": clearing, "treeCount": trees, "seed": seed}
        if path:
            s["path"] = {"start": [r2(path[0][0]), r2(path[0][1])],
                         "end": [r2(path[1][0]), r2(path[1][1])], "width": path[2]}
        self.p["site"] = s

    def write(self, root):
        path = os.path.join(root, "projects", self.p["id"] + ".housewright.json")
        with open(path, "w") as f:
            json.dump(self.p, f, indent=2)
            f.write("\n")
        return path
