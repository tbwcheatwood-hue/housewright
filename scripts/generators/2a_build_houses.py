#!/usr/bin/env python3
"""Deterministic generator for Wave 2A Housewright templates.

Builds four complete, furnished single-storey house projects:
  craftsman-bungalow, modern-farmhouse, backyard-adu-casita, desert-courtyard-ranch

Usage: python3 scripts/generators/2a_build_houses.py
Writes projects/<id>.housewright.json. Standard library only.
"""
import json
import math
import os

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT = os.path.join(ROOT, "projects")

FLOOR_Y = 0.30
DECK_Y = 0.26
EYE = 1.62
EXT_T = 0.22
INT_T = 0.12
H_WALL = 3.0
SQFT = 10.7639


def r2(v):
    return round(float(v) + 0.0, 4)


class Plan:
    """Grid-floorplan builder: rooms are rectangles on shared grid lines. Walls, IDs and
    room seeds are derived automatically and stay watertight."""

    def __init__(self, pid, name, subtitle, description, style, theme, env):
        self.pid = pid
        self.meta = {
            "schemaVersion": 2,
            "id": pid,
            "name": name,
            "subtitle": subtitle,
            "description": description,
            "displayUnits": "imperial",
            "builtIn": True,
            "style": style,
            "materialTheme": theme,
            "environmentPreset": env,
        }
        self.rects = []          # (label, x0, z0, x1, z1)
        self.room_defs = {}      # label -> {id, name, floor, seed_hint}
        self.walls = []
        self.openings = []
        self.furniture = []
        self.decks = []
        self.roofs = []
        self.cameras = []
        self.site = {}
        self._fid = 0
        self._oid = 0

    # ---- design input
    def room_rect(self, label, x0, z0, x1, z1):
        self.rects.append((label, round(x0, 3), round(z0, 3), round(x1, 3), round(z1, 3)))

    def define_room(self, label, rid, name, floor, seed=None):
        self.room_defs[label] = {"id": rid, "name": name, "floor": floor, "seed": seed}

    # ---- derived geometry
    def _labels_at(self, x, z):
        found = set()
        for (label, x0, z0, x1, z1) in self.rects:
            if x0 + 1e-6 < x < x1 - 1e-6 and z0 + 1e-6 < z < z1 - 1e-6:
                found.add(label)
        if len(found) > 1:
            raise ValueError("overlapping rooms at %.2f,%.2f: %s" % (x, z, found))
        return next(iter(found)) if found else None

    def build_walls_and_rooms(self):
        xs = sorted({round(r[1], 3) for r in self.rects} | {round(r[3], 3) for r in self.rects})
        zs = sorted({round(r[2], 3) for r in self.rects} | {round(r[4], 3) for r in self.rects})
        nx, nz = len(xs) - 1, len(zs) - 1
        cells = [[None] * nx for _ in range(nz)]
        for j in range(nz):
            for i in range(nx):
                cx = (xs[i] + xs[i + 1]) * 0.5
                cz = (zs[j] + zs[j + 1]) * 0.5
                cells[j][i] = self._labels_at(cx, cz)
        # elementary wall edges: key (orient, line, start, end) in unit steps
        hedges = {}  # (z, i) -> kind   between row j-1 and j at zs[j]
        vedge = {}  # (x, j) -> kind   between col i-1 and i at xs[i]

        def classify(a, b):
            if a == b:
                return None
            if a is None or b is None:
                return "exterior"
            return "interior"

        for j in range(nz + 1):
            for i in range(nx):
                above = cells[j - 1][i] if j > 0 else None
                below = cells[j][i] if j < nz else None
                k = classify(above, below)
                if k:
                    hedges[(j, i)] = k
        for i in range(nx + 1):
            for j in range(nz):
                left = cells[j][i - 1] if i > 0 else None
                right = cells[j][i] if i < nx else None
                k = classify(left, right)
                if k:
                    vedge[(i, j)] = k

        def h_incident(i, j):
            dirs = set()
            if (j, i) in hedges:
                dirs.add("E")
            if (j, i - 1) in hedges:
                dirs.add("W")
            if (i, j) in vedge:
                dirs.add("S")
            if (i, j - 1) in vedge:
                dirs.add("N")
            return dirs

        def v_incident(i, j):
            return h_incident(i, j)

        # horizontal runs on each z line
        raw = []
        for j in range(nz + 1):
            z = zs[j]
            i = 0
            while i < nx:
                if (j, i) not in hedges:
                    i += 1
                    continue
                kind = hedges[(j, i)]
                start = i
                i += 1
                while i < nx and (j, i) in hedges and hedges[(j, i)] == kind and h_incident(i, j) == {"E", "W"}:
                    i += 1
                raw.append({"orient": "h", "line": z, "a": xs[start], "b": xs[i], "kind": kind, "axis_order": (z, xs[start])})
        for i in range(nx + 1):
            x = xs[i]
            j = 0
            while j < nz:
                if (i, j) not in vedge:
                    j += 1
                    continue
                kind = vedge[(i, j)]
                start = j
                j += 1
                while j < nz and (i, j) in vedge and vedge[(i, j)] == kind and v_incident(i, j) == {"N", "S"}:
                    j += 1
                raw.append({"orient": "v", "line": x, "a": zs[start], "b": zs[j], "kind": kind, "axis_order": (x, zs[start])})
        raw.sort(key=lambda w: (w["orient"], w["axis_order"]))
        self.walls = []
        self._wall_seq = 0
        for w in raw:
            self._wall_seq += 1
            wid = "w-%03d" % self._wall_seq
            if w["orient"] == "h":
                a, b = [w["a"], w["line"]], [w["b"], w["line"]]
            else:
                a, b = [w["line"], w["a"]], [w["line"], w["b"]]
            t = EXT_T if w["kind"] == "exterior" else INT_T
            name = ("Exterior wall %d" if w["kind"] == "exterior" else "Interior wall %d") % self._wall_seq
            self.walls.append({
                "id": wid, "name": name, "a": [r2(a[0]), r2(a[1])], "b": [r2(b[0]), r2(b[1])],
                "thickness": t, "height": H_WALL, "kind": w["kind"],
                "exteriorMaterial": "cedar", "interiorMaterial": "plaster",
                "levelId": "main", "entityType": "Wall",
            })
        # rooms: seed = centre of the largest elementary cell for each label
        best = {}
        for j in range(nz):
            for i in range(nx):
                lab = cells[j][i]
                if not lab:
                    continue
                area = (xs[i + 1] - xs[i]) * (zs[j + 1] - zs[j])
                if lab not in best or area > best[lab][0]:
                    best[lab] = (area, (xs[i] + xs[i + 1]) * 0.5, (zs[j] + zs[j + 1]) * 0.5)
        self.rooms = []
        for lab, d in self.room_defs.items():
            if lab not in best:
                raise ValueError("room label %s has no floor cells" % lab)
            seed = d.get("seed") or [r2(best[lab][1]), r2(best[lab][2])]
            self.rooms.append({
                "id": d["id"], "name": d["name"], "seed": [r2(seed[0]), r2(seed[1])],
                "floorMaterial": d["floor"], "levelId": "main", "entityType": "Space",
            })
        for lab in best:
            if lab not in self.room_defs:
                raise ValueError("floor label %s has no room definition" % lab)
        self._xs, self._zs = xs, zs
        self._cells = cells
        return cells

    # ---- clear interior bounds of a room rect piece
    def clear(self, x0, z0, x1, z1):
        cx = (x0 + x1) * 0.5
        cz = (z0 + z1) * 0.5
        lab = self._labels_at(cx, cz)

        def side(nx, nz):
            l2 = self._labels_at(*self._nearest_cell_center(nx, nz, lab))
            if l2 == lab:
                return 0.0
            return (EXT_T if l2 is None else INT_T) * 0.5

        c = lambda nxx, nzz: self._labels_at(self._clamp_center(nxx, cz), nzz)
        left = self._label_beyond(x0 - 0.05, cz)
        right = self._label_beyond(x1 + 0.05, cz)
        north = self._label_beyond(cx, z0 - 0.05)
        south = self._label_beyond(cx, z1 + 0.05)
        tl = 0.0 if left == lab else (EXT_T if left is None else INT_T) * 0.5
        tr = 0.0 if right == lab else (EXT_T if right is None else INT_T) * 0.5
        tn = 0.0 if north == lab else (EXT_T if north is None else INT_T) * 0.5
        ts = 0.0 if south == lab else (EXT_T if south is None else INT_T) * 0.5
        return (x0 + tl, z0 + tn, x1 - tr, z1 - ts)

    def _label_beyond(self, x, z):
        return self._labels_at(x, z)

    def _nearest_cell_center(self, x, z, lab):
        return x, z

    def _clamp_center(self, x, z):
        return x, z

    def inner(self, x0, z0, x1, z1):
        """Clear interior rectangle of a room grid rectangle."""
        x0, z0, x1, z1 = round(x0, 3), round(z0, 3), round(x1, 3), round(z1, 3)
        cx = (x0 + x1) * 0.5
        cz = (z0 + z1) * 0.5
        lab = self._labels_at(cx, cz)
        dl = self._labels_at(x0 - 0.08, cz)
        dr = self._labels_at(x1 + 0.08, cz)
        dn = self._labels_at(cx, z0 - 0.08)
        ds = self._labels_at(cx, z1 + 0.08)
        tl = 0.0 if dl == lab else (EXT_T if dl is None else INT_T) * 0.5
        tr = 0.0 if dr == lab else (EXT_T if dr is None else INT_T) * 0.5
        tn = 0.0 if dn == lab else (EXT_T if dn is None else INT_T) * 0.5
        ts = 0.0 if ds == lab else (EXT_T if ds is None else INT_T) * 0.5
        return (x0 + tl, z0 + tn, x1 - tr, z1 - ts)

    # ---- openings
    def wall_len(self, w):
        return abs(w["b"][0] - w["a"][0]) + abs(w["b"][1] - w["a"][1])

    def find_wall(self, orient, line, lo, hi):
        cands = []
        for w in self.walls:
            a, b = w["a"], w["b"]
            if orient == "h":
                if abs(a[1] - line) > 1e-6 or abs(b[1] - line) > 1e-6:
                    continue
                wlo, whi = min(a[0], b[0]), max(a[0], b[0])
            else:
                if abs(a[0] - line) > 1e-6 or abs(b[0] - line) > 1e-6:
                    continue
                wlo, whi = min(a[1], b[1]), max(a[1], b[1])
            if wlo - 1e-6 <= lo and hi <= whi + 1e-6:
                cands.append(w)
        return cands

    def opening(self, orient, line, coord, kind, width, height, sill, label, **extra):
        lo = coord - width * 0.5 - 0.121
        hi = coord + width * 0.5 + 0.121
        cands = self.find_wall(orient, line, lo, hi)
        if not cands:
            raise ValueError("no single wall on %s=%.2f covers opening %s at %.2f" % (orient, line, label, coord))
        # pick the longest candidate
        w = max(cands, key=lambda x: self.wall_len(x))
        a, b = w["a"], w["b"]
        if orient == "h":
            offset = coord - a[0] if b[0] >= a[0] else a[0] - coord
        else:
            offset = coord - a[1] if b[1] >= a[1] else a[1] - coord
        self._oid += 1
        oid = "o-%03d" % self._oid
        o = {
            "id": oid, "wallId": w["id"], "kind": kind, "offset": r2(offset),
            "width": r2(width), "height": r2(height), "sill": r2(sill), "label": label,
        }
        if kind in ("door", "slider"):
            o["swing"] = extra.pop("swing", "north")
            o["hinge"] = extra.pop("hinge", "start")
        for k, v in extra.items():
            o[k] = v
        o["entityType"] = "Door" if kind in ("door", "slider") else ("Window" if kind == "window" else "Opening")
        self.openings.append(o)
        return oid

    # ---- furniture
    def F(self, fid, ftype, name, x, z, rot_deg, w, d, h, mat, collision=True, elevation=0.0, variant=None):
        self._fid += 1
        rec = {
            "id": fid or "f-%03d" % self._fid, "type": ftype, "name": name,
            "position": [r2(x), r2(z)], "rotation": r2(math.radians(rot_deg)),
            "width": r2(w), "depth": r2(d), "height": r2(h), "material": mat,
            "elevation": r2(elevation), "collision": bool(collision),
            "levelId": "main", "entityType": "Furniture",
        }
        if variant is not None:
            rec["variant"] = variant
        self.furniture.append(rec)
        return rec

    def P(self, fid, name, x, z, w=0.36, d=0.36, h=0.34, elevation=1.98, mat="smoked-metal"):
        return self.F(fid, "pendant", name, x, z, 0, w, d, h, mat, collision=False, elevation=elevation)

    def plant(self, fid, x, z, scale=1.0, mat="terracotta"):
        return self.F(fid, "plant", "Potted plant", x, z, 0, 0.5 * scale, 0.5 * scale, 1.3 * scale, mat, collision=False)

    def rug(self, fid, name, x, z, w, d, rot_deg=0, mat="rug-jute"):
        return self.F(fid, "rug", name, x, z, rot_deg, w, d, 0.012, mat, collision=False, elevation=0.006)

    # ---- deck
    def deck(self, did, name, x0, z0, x1, z1, mat="deck-wood", railings=None, steps=None, elevation=DECK_Y):
        poly = [[r2(x0), r2(z0)], [r2(x1), r2(z0)], [r2(x1), r2(z1)], [r2(x0), r2(z1)]]
        d = {
            "id": did, "name": name, "polygon": poly, "elevation": elevation,
            "thickness": 0.14, "material": mat, "railings": railings or [],
            "levelId": "main", "entityType": "Slab",
        }
        if steps:
            d["steps"] = steps
        self.decks.append(d)

    # ---- roof
    def roof(self, rid, rtype, footprint, base_h, ridge_h, ridge_axis="x", slope_dir="+z", pitch=0.5,
             overhang=0.62, gable_overhang=0.46, material="standing-seam", fascia="charcoal-metal", soffit="cedar"):
        r = {
            "id": rid, "type": rtype, "levelId": "main", "entityType": "Roof",
            "baseHeight": r2(base_h), "ridgeHeight": r2(ridge_h),
            "overhang": overhang, "thickness": 0.16, "material": material,
            "fasciaMaterial": fascia, "soffitMaterial": soffit,
            "footprint": [r2(v) for v in footprint],
        }
        if rtype == "gable":
            r["ridgeAxis"] = ridge_axis
            r["gableOverhang"] = gable_overhang
        if rtype == "shed":
            r["slopeDir"] = slope_dir
        if rtype == "hip":
            r["gableOverhang"] = 0.0
        self.roofs.append(r)
        return r

    # ---- camera
    def cam(self, cid, name, purpose, pos, target, fov, mode="orbit", lighting="golden", tags=None):
        self.cameras.append({
            "id": cid, "name": name, "purpose": purpose,
            "position": [r2(pos[0]), r2(pos[1]), r2(pos[2])],
            "target": [r2(target[0]), r2(target[1]), r2(target[2])],
            "fov": fov, "mode": mode, "lighting": lighting, "tags": tags or [],
        })

    def standard_cameras(self, cx, cz, W, D, kitchen_pos, kitchen_tgt, living_pos, living_tgt, deck_side="south", extra_out=0.0):
        ey = FLOOR_Y + EYE
        self.cam("cam-plan", "Live model", "The drawing-board companion view.",
                 [cx - W * 0.75 - 4.0, 14.2, cz + D * 0.85 + 4.0], [cx, 1.2, cz + 0.4], 32.0, "orbit", "daylight", ["plan"])
        self.cam("cam-approach", "Approach", "First read from the front of the house.",
                 [cx - W * 0.45 - 4.0, 3.4, cz + D * 0.5 + 8.4 + extra_out], [cx, 2.1, cz + 0.6], 38.0, "orbit", "golden", ["walkthrough", "comparison"])
        self.cam("cam-kitchen", "Kitchen", "Interior view from the kitchen side.",
                 kitchen_pos, kitchen_tgt, 60.0, "walk", "golden", ["walkthrough", "comparison"])
        self.cam("cam-living", "Living Room", "Interior view of the living area.",
                 living_pos, living_tgt, 58.0, "walk", "golden", ["walkthrough", "comparison"])
        self.cam("cam-deck", "Deck", "Outdoor view from the deck or patio.",
                 [cx - 2.0, 2.35, cz + D * 0.5 + 8.0 + extra_out], [cx, 2.25, cz + 1.0], 44.0, "orbit", "golden", ["walkthrough", "comparison", "reveal"])
        self.cam("cam-cutaway", "Cutaway", "Fixed outdoor camera for the section sweep.",
                 [cx - 2.0, 2.35, cz + D * 0.5 + 8.0 + extra_out], [cx, 2.25, cz + 1.0], 44.0, "orbit", "golden", ["build", "reveal", "comparison"])
        self.cam("cam-build", "Build overview", "Three-quarter view for stages and sections.",
                 [cx - W * 0.7 - 4.5, 7.6, cz + D * 0.65 + 7.0 + extra_out], [cx, 1.5, cz + 0.6], 40.0, "orbit", "golden", ["build", "comparison"])

    def to_project(self):
        meta = dict(self.meta)
        meta["levels"] = [{
            "id": "main", "name": "Main floor", "elevation_mm": 300,
            "ceiling_height_mm": 2700, "floor_thickness_mm": 300,
            "foundation_type": "slab-on-grade",
        }]
        meta["walls"] = self.walls
        meta["openings"] = self.openings
        meta["rooms"] = self.rooms
        meta["furniture"] = self.furniture
        meta["decks"] = self.decks
        meta["roofs"] = self.roofs
        meta["stairs"] = []
        meta["mepNodes"] = []
        meta["mepRuns"] = []
        meta["underlays"] = []
        meta["cameras"] = self.cameras
        meta["defaultCameraId"] = "cam-approach"
        meta["planCameraId"] = "cam-plan"
        meta["site"] = self.site
        return meta

    def write(self):
        proj = self.to_project()
        path = os.path.join(OUT, self.pid + ".housewright.json")
        with open(path, "w", encoding="utf-8") as f:
            json.dump(proj, f, indent=2)
            f.write("\n")
        return path


# ===========================================================================
# 1. Craftsman Bungalow (~1,650 sq ft, 3 bed / 2 bath)
# ===========================================================================
def build_bungalow():
    p = Plan(
        "craftsman-bungalow", "Craftsman Bungalow",
        "Three bedrooms · two baths · one story",
        "A deep-porch Craftsman bungalow with a stone hearth in the front living room, formal dining, a rear kitchen with pantry, and a private primary suite.", 
        "Craftsman", "craftsman_warm", "suburban_lawn",
    )
    # Footprint x 0..18.0, z 0..9.6. North = z 0 (back), south = z 9.6 (front porch).
    # --- North row (bedroom wing)
    p.room_rect("primary", 0.0, 0.0, 5.2, 4.2)
    p.room_rect("pbath", 5.2, 0.0, 7.8, 2.1)
    p.room_rect("wic", 5.2, 2.1, 7.8, 4.2)
    p.room_rect("bed2", 7.8, 0.0, 10.8, 4.2)
    p.room_rect("bed3", 10.8, 0.0, 15.0, 4.2)
    p.room_rect("bath2", 15.0, 0.0, 18.0, 4.2)
    # --- Hall
    p.room_rect("hall", 0.0, 4.2, 18.0, 5.4)
    # --- Front row: living, dining, kitchen (L) + pantry
    p.room_rect("living", 0.0, 5.4, 6.4, 9.6)
    p.room_rect("dining", 6.4, 5.4, 11.4, 9.6)
    p.room_rect("kitchen", 11.4, 5.4, 15.6, 9.6)
    p.room_rect("kitchen", 15.6, 7.0, 18.0, 9.6)
    p.room_rect("pantry", 15.6, 5.4, 18.0, 7.0)

    p.define_room("primary", "room-primary", "Primary Bedroom", "oak-floor")
    p.define_room("pbath", "room-pbath", "Primary Bath", "bath-tile")
    p.define_room("wic", "room-wic", "Walk-in Closet", "oak-floor")
    p.define_room("bed2", "room-bed2", "Bedroom 2", "oak-floor")
    p.define_room("bed3", "room-bed3", "Bedroom 3", "oak-floor")
    p.define_room("bath2", "room-bath2", "Bath 2", "bath-tile")
    p.define_room("hall", "room-hall", "Gallery Hall", "oak-floor")
    p.define_room("living", "room-living", "Living Room", "oak-floor")
    p.define_room("dining", "room-dining", "Dining Room", "oak-floor")
    p.define_room("kitchen", "room-kitchen", "Kitchen", "oak-floor")
    p.define_room("pantry", "room-pantry", "Pantry", "oak-floor")
    p.build_walls_and_rooms()

    # --- Exterior openings
    # North wall z=0 (x 0..18)
    p.opening("h", 0.0, 2.6, "window", 1.6, 1.35, 0.85, "Primary bedroom north window")
    p.opening("h", 0.0, 6.5, "window", 0.8, 0.7, 1.40, "Primary bath clerestory")
    p.opening("h", 0.0, 9.3, "window", 1.3, 1.35, 0.85, "Bedroom 2 north window")
    p.opening("h", 0.0, 12.0, "window", 1.4, 1.35, 0.85, "Bedroom 3 north window west")
    p.opening("h", 0.0, 14.0, "window", 1.0, 1.35, 0.85, "Bedroom 3 north window east")
    p.opening("h", 0.0, 16.5, "window", 0.8, 0.7, 1.40, "Bath 2 clerestory")
    # South wall z=9.6 (x 0..18)
    p.opening("h", 9.6, 3.0, "door", 0.95, 2.10, 0.02, "Front entry door", hinge="end")
    p.opening("h", 9.6, 7.6, "window", 1.2, 1.35, 0.85, "Dining west window")
    p.opening("h", 9.6, 10.0, "window", 1.0, 1.35, 0.85, "Dining east window")
    p.opening("h", 9.6, 13.4, "window", 1.4, 1.10, 1.05, "Kitchen sink window")
    p.opening("h", 9.6, 16.8, "window", 1.2, 1.10, 1.05, "Kitchen breakfast window")
    # West wall x=0 (z 0..9.6)
    p.opening("v", 0.0, 2.1, "window", 1.2, 1.35, 0.85, "Primary bedroom west window")
    p.opening("v", 0.0, 6.30, "window", 1.2, 1.35, 0.85, "Living room west window")
    # East wall x=18 (z 0..9.6)
    p.opening("v", 18.0, 1.3, "window", 0.8, 0.7, 1.40, "Bath 2 east clerestory")
    p.opening("v", 18.0, 8.3, "window", 1.0, 1.10, 1.05, "Kitchen east window")
    # --- Interior openings
    # Hall north wall z=4.2 (x 0..18)
    p.opening("h", 4.2, 2.6, "door", 0.90, 2.10, 0.0, "Primary bedroom door")
    p.opening("h", 4.2, 9.3, "door", 0.90, 2.10, 0.0, "Bedroom 2 door")
    p.opening("h", 4.2, 12.9, "door", 0.90, 2.10, 0.0, "Bedroom 3 door")
    p.opening("h", 4.2, 16.5, "door", 0.80, 2.10, 0.0, "Bath 2 door", hinge="end")
    # Hall south wall z=5.4 (x 0..18)
    p.opening("h", 5.4, 3.2, "opening", 1.60, 2.25, 0.0, "Living cased opening")
    p.opening("h", 5.4, 8.9, "opening", 1.40, 2.25, 0.0, "Dining cased opening")
    p.opening("h", 5.4, 12.2, "door", 0.90, 2.10, 0.0, "Kitchen hall door")
    # Primary bedroom east wall x=5.2 (z 0..4.2): bath door + WIC door
    p.opening("v", 5.2, 1.05, "door", 0.80, 2.10, 0.0, "Primary bath door", hinge="end")
    p.opening("v", 5.2, 3.15, "door", 0.80, 2.10, 0.0, "Walk-in closet door")
    # Living / dining wall x=6.4 (z 5.4..9.6)
    p.opening("v", 6.4, 7.5, "opening", 2.40, 2.25, 0.0, "Living to dining opening")
    # Dining / kitchen wall x=11.4 (z 5.4..9.6)
    p.opening("v", 11.4, 7.4, "opening", 2.20, 2.25, 0.0, "Dining to kitchen opening")
    # Pantry south wall z=7.0 (x 15.6..18)
    p.opening("h", 7.0, 16.2, "door", 0.80, 2.10, 0.0, "Pantry door")

    # --- Furniture: Living Room (clear x 0.11..6.34, z 5.46..9.49)
    p.F("living-fireplace", "fireplace", "Stone fireplace with mantel", 0.405, 8.10, 90, 1.8, 0.55, 1.65, "rock")
    p.F("living-rug", "rug", "Jute rug", 2.9, 8.0, 0, 3.2, 2.6, 0.012, "rug-jute", False, 0.006)
    p.F("living-sofa", "sofa", "Linen sofa", 4.55, 8.10, -90, 2.3, 0.95, 0.86, "linen")
    p.F("living-coffee", "coffee-table", "Oak coffee table", 2.95, 8.10, 90, 1.1, 0.62, 0.40, "oak-furniture")
    p.F("living-armchair", "armchair", "Forest linen armchair", 2.9, 6.15, 0, 0.82, 0.84, 0.84, "linen-green")
    p.F("living-sidetable", "side-table", "Oak side table", 4.35, 6.30, 0, 0.46, 0.46, 0.52, "oak-furniture")
    p.F("living-lamp", "floor-lamp", "Smoked steel floor lamp", 5.95, 5.90, 0, 0.38, 0.38, 1.55, "smoked-metal")
    p.plant("living-plant", 5.85, 9.05, 0.9)

    # --- Dining Room (clear x 6.46..11.34, z 5.46..9.49)
    p.F("dining-table", "dining-table", "Oak dining table", 8.9, 7.55, 0, 1.8, 0.95, 0.75, "oak-furniture")
    p.F("dining-chair-n1", "dining-chair", "Dining chair", 8.25, 6.86, 0, 0.46, 0.48, 0.86, "oak-furniture")
    p.F("dining-chair-n2", "dining-chair", "Dining chair", 9.55, 6.86, 0, 0.46, 0.48, 0.86, "oak-furniture")
    p.F("dining-chair-s1", "dining-chair", "Dining chair", 8.25, 8.24, 180, 0.46, 0.48, 0.86, "oak-furniture")
    p.F("dining-chair-s2", "dining-chair", "Dining chair", 9.55, 8.24, 180, 0.46, 0.48, 0.86, "oak-furniture")
    p.F("dining-bench", "dining-bench", "Dining bench", 8.9, 8.70, 180, 1.5, 0.36, 0.46, "oak-furniture")
    p.rug("dining-rug", "Dining rug", 8.9, 7.55, 2.9, 2.2)
    p.P("dining-pendant", "Dining pendant", 8.9, 7.55, 0.42, 0.42, 0.32, 2.02)
    p.plant("dining-plant", 10.85, 5.85, 0.8)

    # --- Kitchen: main area clear x 11.46..15.54 (z 5.46..9.49), east part x 15.54? open z 7.06..9.49 to x 17.89
    p.F("kitchen-sink", "kitchen-run", "Sink run & upper cabinets", 13.3, 9.16, 180, 1.6, 0.64, 0.92, "oak-furniture", variant="sink")
    p.F("kitchen-range", "range", "Induction range & hood", 14.55, 9.16, 180, 0.76, 0.66, 0.92, "smoked-metal", variant="range")
    p.F("kitchen-base", "kitchen-run", "Base cabinets", 15.5, 9.16, 180, 0.80, 0.64, 0.92, "oak-furniture", variant="base")
    p.F("kitchen-fridge", "fridge", "Refrigerator", 14.75, 5.86, 0, 0.88, 0.72, 2.15, "smoked-metal")
    p.F("kitchen-island", "kitchen-island", "Kitchen island", 13.4, 7.15, 0, 2.2, 0.95, 0.93, "oak-furniture")
    for i, sx in enumerate([12.7, 13.4, 14.1]):
        p.F("kitchen-stool-%d" % (i + 1), "barstool", "Bar stool", sx, 7.90, 0, 0.42, 0.44, 1.0, "oak-furniture")
    p.P("kitchen-pendant-a", "Island pendant", 12.9, 7.15, 0.36, 0.36, 0.34, 2.0)
    p.P("kitchen-pendant-b", "Island pendant", 13.9, 7.15, 0.36, 0.36, 0.34, 2.0)
    p.plant("kitchen-herb", 16.55, 7.55, 0.55, "ceramic")

    # --- Pantry (room 15.6..18 z 5.4..7.0 -> clear x 15.66..17.89, z 5.46..6.94; door on south wall at x 16.2)
    p.F("pantry-shelving", "closet-shelving", "Pantry shelving", 17.60, 6.20, -90, 1.25, 0.50, 2.10, "oak-furniture")

    # --- Primary Bedroom (clear x 0.11..5.14, z 0.11..4.14)
    p.rug("primary-rug", "Jute rug", 2.6, 1.75, 2.9, 2.2)
    p.F("primary-bed", "king-bed", "King bed with linen", 2.6, 1.16, 0, 1.93, 2.05, 0.55, "walnut")
    p.F("primary-night-a", "nightstand", "Oak nightstand", 1.32, 0.34, 0, 0.48, 0.40, 0.50, "oak-furniture")
    p.F("primary-night-b", "nightstand", "Oak nightstand", 3.88, 0.34, 0, 0.48, 0.40, 0.50, "oak-furniture")
    p.F("primary-dresser", "dresser", "Oak dresser", 5.14 - 0.25, 2.20, -90, 1.0, 0.46, 0.80, "oak-furniture")
    p.F("primary-lamp", "floor-lamp", "Floor lamp", 4.70, 3.72, 0, 0.36, 0.36, 1.55, "smoked-metal")
    p.plant("primary-plant", 0.55, 3.75, 0.7)

    # --- Primary Bath (clear x 5.26..7.74, z 0.11..2.04)
    p.F("pbath-shower", "shower", "Glass shower", 7.10, 0.58, 0, 1.20, 0.90, 2.10, "bath-tile")
    p.F("pbath-vanity", "vanity", "Oak vanity", 6.0, 1.78, 180, 1.10, 0.50, 0.86, "oak-furniture")
    p.F("pbath-toilet", "toilet", "Toilet", 7.2, 1.69, 180, 0.42, 0.68, 0.78, "ceramic")

    # --- Walk-in Closet (clear x 5.26..7.74, z 2.16..4.14)
    p.F("wic-shelving", "closet-shelving", "Closet shelving", 7.44, 3.15, -90, 1.6, 0.55, 2.10, "oak-furniture")

    # --- Bedroom 2 (clear x 7.86..10.74, z 0.11..4.14)
    p.rug("bed2-rug", "Jute rug", 9.3, 1.65, 2.3, 1.9)
    p.F("bed2-bed", "bed", "Bed with linen", 9.3, 1.16, 0, 1.60, 2.05, 0.55, "walnut")
    p.F("bed2-night", "nightstand", "Oak nightstand", 8.10, 0.34, 0, 0.46, 0.40, 0.50, "oak-furniture")
    p.F("bed2-dresser", "dresser", "Oak dresser", 10.74 - 0.25, 3.45, -90, 1.0, 0.46, 0.80, "oak-furniture")

    # --- Bedroom 3 (clear x 10.86..14.94, z 0.11..4.14)
    p.rug("bed3-rug", "Jute rug", 12.0, 1.65, 2.1, 1.9)
    p.F("bed3-bed", "bed", "Bed with linen", 11.95, 1.16, 0, 1.60, 2.05, 0.55, "walnut")
    p.F("bed3-night", "nightstand", "Oak nightstand", 12.98, 0.34, 0, 0.46, 0.40, 0.50, "oak-furniture")
    p.F("bed3-wardrobe", "wardrobe", "Oak wardrobe", 14.94 - 0.31, 3.10, -90, 1.20, 0.58, 2.15, "oak-furniture")

    # --- Bath 2 (clear x 15.06..17.89, z 0.11..4.14)
    p.F("bath2-tub", "bathtub", "Bone ceramic tub", 16.0, 0.48, 0, 1.65, 0.72, 0.58, "ceramic")
    p.F("bath2-vanity", "vanity", "Oak vanity with basin", 17.62, 2.90, -90, 1.0, 0.50, 0.86, "oak-furniture")
    p.F("bath2-toilet", "toilet", "Toilet", 15.42, 2.30, 90, 0.42, 0.68, 0.78, "ceramic")

    # --- Front porch deck (south of living/dining) with columns and porch seating
    # Deck x 0.4..11.0, z 9.6..12.2; steps x 4.4 width 2.0
    p.deck("porch", "Covered front porch", 0.4, 9.6, 11.0, 12.2, "deck-wood", railings=[
        {"a": [0.4, 9.61], "b": [0.4, 12.2]},
        {"a": [0.4, 12.2], "b": [3.35, 12.2]},
        {"a": [5.45, 12.2], "b": [11.0, 12.2]},
        {"a": [11.0, 12.2], "b": [11.0, 9.61]},
    ], steps={"x": 4.4, "z": 12.2, "width": 2.0, "count": 3, "depth": 0.32})
    for i, cxp in enumerate([0.85, 3.10, 5.70, 10.55]):
        p.F("porch-column-%d" % (i + 1), "porch-column", "Porch column", cxp, 11.85, 0, 0.30, 0.30, 2.70, "cedar")
    p.F("porch-table", "deck-table", "Porch tea table", 8.55, 10.95, 0, 0.95, 0.80, 0.72, "oak-furniture")
    p.F("porch-chair-a", "deck-chair", "Deck chair", 7.65, 10.95, 90, 0.60, 0.62, 0.82, "linen-green")
    p.F("porch-chair-b", "deck-chair", "Deck chair", 9.45, 10.95, -90, 0.60, 0.62, 0.82, "linen-green")
    p.plant("porch-plant", 1.35, 10.25, 0.85)

    # --- Roof: main gable (ridge along x) + porch shed roof
    p.roof("roof-main", "gable", [0.0, 0.0, 18.0, 9.6], 3.30, 3.30 + 0.49 * (4.8 + 0.62), ridge_axis="x")
    p.roof("roof-porch", "shed", [0.0, 9.71, 11.0, 12.35], 2.70, 3.18, slope_dir="+z", overhang=0.20, material="standing-seam")

    # --- Cameras
    p.standard_cameras(9.0, 4.8, 18.0, 9.6,
                       [13.4, FLOOR_Y + EYE, 6.05], [9.6, 1.35, 8.4],
                       [5.55, FLOOR_Y + EYE, 7.35], [2.2, 1.3, 8.2], extra_out=2.6)
    # validate walk spawns: kitchen spawn [13.4, 6.05] is between island north edge 6.675? island z 6.675..7.625; fridge at x 14.31..15.19 z 5.46..6.19;
    # keep a clear spawn at [12.9, 6.25] and living spawn [5.7, 6.2].
    for c in p.cameras:
        if c["id"] == "cam-kitchen":
            c["position"] = [12.9, r2(FLOOR_Y + EYE), 6.25]
            c["target"] = [10.4, 1.35, 8.7]
        if c["id"] == "cam-living":
            c["position"] = [5.35, r2(FLOOR_Y + EYE), 6.65]
            c["target"] = [1.2, 1.3, 8.6]

    # --- Site (suburban_lawn)
    p.site = {
        "radius": 46.0, "treeCount": 36, "seed": 41, "clearingRadius": 15.5,
        "path": {"start": [4.4, 13.0], "end": [4.7, 27.0], "width": 3.0},
    }
    p.meta["footprintLabel"] = "60 × 32 ft"
    return p


def main():
    os.makedirs(OUT, exist_ok=True)
    builders = [build_bungalow]
    for b in builders:
        p = b()
        path = p.write()
        print("wrote", path)


if __name__ == "__main__":
    main()
