#!/usr/bin/env python3
"""Generator: Alpine A-Frame Retreat (~1,250 sq ft, 2 bed / 1.5 bath, 1 story).

Steep gable roof with the ridge front-to-back, a full-height glass gable wall facing the front
view deck, wood stove focal point, compact kitchen, two bedrooms, full bath, powder room and a
laundry utility nook.
"""
import importlib.util
import os

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("hw2a_base", os.path.join(HERE, "2a_build_houses.py"))
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
Plan = base.Plan
FLOOR_Y, EYE = base.FLOOR_Y, base.EYE


def build_aframe():
    p = Plan(
        "alpine-aframe-retreat", "Alpine A-Frame Retreat",
        "Two bedrooms · one and a half baths · one story",
        "A steep-roofed alpine retreat with a gable-end glass wall, a wood-burning stove, a "
        "compact kitchen, two bedrooms and a wide front view deck facing the ridge.",
        "Alpine A-Frame", "woodland_timber", "alpine_ridge",
    )
    # Footprint x 0..10.4, z 0..12.0. Great room at the south front (z 6.4..12).
    p.room_rect("bed1", 0.0, 0.0, 4.4, 3.6)
    p.room_rect("bed2", 6.2, 0.0, 10.4, 3.6)
    p.room_rect("hall", 4.4, 0.0, 6.2, 6.4)
    p.room_rect("bath", 0.0, 3.6, 4.4, 6.4)
    p.room_rect("powder", 6.2, 3.6, 8.0, 6.4)
    p.room_rect("utility", 8.0, 3.6, 10.4, 6.4)
    p.room_rect("great", 0.0, 6.4, 10.4, 12.0)

    p.define_room("bed1", "room-bed1", "Bedroom 1", "oak-floor")
    p.define_room("bed2", "room-bed2", "Bedroom 2", "oak-floor")
    p.define_room("hall", "room-hall", "Entry Hall", "oak-floor")
    p.define_room("bath", "room-bath", "Bath", "bath-tile")
    p.define_room("powder", "room-powder", "Powder Room", "bath-tile")
    p.define_room("utility", "room-utility", "Laundry Utility", "concrete")
    p.define_room("great", "room-great", "Great Room & Kitchen", "oak-floor")
    p.build_walls_and_rooms()

    # --- Gable-end glass wall (south z=12, x 0..10.4): large gable window, sliders, side lights.
    p.opening("h", 12.0, 1.4, "window", 1.8, 1.4, 0.8, "Great room west window")
    p.opening("h", 12.0, 5.2, "window", 3.0, 2.5, 0.42, "Gable-end feature glazing", gable=True)
    p.opening("h", 12.0, 8.3, "slider", 1.8, 2.35, 0.03, "Deck slider")
    # --- Other exterior windows.
    p.opening("h", 0.0, 2.2, "window", 1.6, 1.35, 0.85, "Bedroom 1 north window")
    p.opening("v", 0.0, 1.8, "window", 1.2, 1.3, 0.85, "Bedroom 1 west window")
    p.opening("h", 0.0, 8.3, "window", 1.6, 1.35, 0.85, "Bedroom 2 north window")
    p.opening("v", 10.4, 1.8, "window", 1.2, 1.3, 0.85, "Bedroom 2 east window")
    p.opening("h", 0.0, 5.3, "window", 0.8, 1.0, 1.1, "Hall window")
    p.opening("v", 0.0, 4.7, "window", 0.8, 0.8, 1.3, "Bath window")
    p.opening("v", 10.4, 5.0, "window", 0.8, 1.0, 1.1, "Utility window")
    p.opening("v", 0.0, 9.0, "window", 1.2, 1.2, 0.95, "Great room west window")
    p.opening("v", 10.4, 8.4, "window", 1.2, 1.2, 0.95, "Great room east window")

    # --- Interior doors and opening.
    p.opening("v", 4.4, 2.0, "door", 0.9, 2.1, 0.0, "Bedroom 1 door", hinge="start")
    p.opening("v", 6.2, 2.0, "door", 0.9, 2.1, 0.0, "Bedroom 2 door", hinge="start")
    p.opening("v", 4.4, 5.0, "door", 0.8, 2.1, 0.0, "Bath door", hinge="start")
    p.opening("v", 6.2, 5.0, "door", 0.7, 2.1, 0.0, "Powder room door", hinge="end")
    p.opening("h", 6.4, 5.3, "opening", 1.2, 2.2, 0.0, "Hall to great room opening")
    p.opening("h", 6.4, 9.2, "door", 0.8, 2.1, 0.0, "Utility door", hinge="end")

    # --- Bedroom 1 (clear x 0.11..4.29, z 0.11..3.54)
    p.rug("bed1-rug", "Wool rug", 2.2, 1.9, 2.8, 2.0)
    p.F("bed1-bed", "bed", "Pine bed with wool throw", 2.2, 1.135, 0, 1.6, 2.0, 0.55, "walnut")
    p.F("bed1-night-a", "nightstand", "Nightstand", 0.8, 0.35, 0, 0.46, 0.40, 0.50, "oak-furniture")
    p.F("bed1-night-b", "nightstand", "Nightstand", 3.6, 0.35, 0, 0.46, 0.40, 0.50, "oak-furniture")
    p.F("bed1-dresser", "dresser", "Dresser", 4.0, 2.6, -90, 1.2, 0.46, 0.8, "oak-furniture")
    p.plant("bed1-plant", 0.5, 3.1, 0.6)

    # --- Bedroom 2 (clear x 6.26..10.29, z 0.11..3.54)
    p.rug("bed2-rug", "Wool rug", 8.3, 1.9, 2.8, 2.0)
    p.F("bed2-bunk", "bunk-bed", "Timber bunk bed", 8.3, 1.16, 0, 1.0, 2.1, 1.75, "oak-furniture")
    p.F("bed2-dresser", "dresser", "Dresser", 6.5, 2.8, 90, 1.1, 0.46, 0.8, "oak-furniture")
    p.plant("bed2-plant", 9.95, 3.15, 0.55)

    # --- Entry Hall (clear x 4.46..6.14, z 0.11..6.34)
    p.F("hall-bench", "dining-bench", "Entry bench", 5.3, 3.6, 90, 1.2, 0.36, 0.46, "oak-furniture")
    p.F("hall-shelf", "closet-shelving", "Coat shelving", 5.3, 0.38, 0, 1.4, 0.5, 2.1, "oak-furniture")

    # --- Bath (clear x 0.11..4.29, z 3.66..6.34)
    p.F("bath-vanity", "double-vanity", "Double vanity", 1.4, 3.965, 0, 1.8, 0.55, 0.9, "oak-furniture")
    p.F("bath-toilet", "toilet", "Toilet", 0.48, 5.4, 90, 0.42, 0.68, 0.78, "ceramic")
    p.F("bath-tub", "freestanding-tub", "Freestanding tub", 1.8, 5.91, 0, 1.7, 0.8, 0.6, "ceramic")
    p.F("bath-shower", "shower", "Glass shower", 3.5, 5.86, 180, 1.2, 0.9, 2.1, "bath-tile")

    # --- Powder room (clear x 6.26..7.94, z 3.66..6.34)
    p.F("powder-toilet", "toilet", "Toilet", 7.57, 4.5, -90, 0.42, 0.68, 0.78, "ceramic")
    p.F("powder-vanity", "vanity", "Compact vanity", 7.0, 6.06, 180, 0.6, 0.5, 0.86, "oak-furniture")

    # --- Utility / laundry (clear x 8.06..10.29, z 3.66..6.34)
    p.F("util-washer", "washer", "Washer", 8.75, 4.04, 0, 0.68, 0.7, 0.95, "ceramic")
    p.F("util-dryer", "dryer", "Dryer", 9.45, 4.04, 0, 0.68, 0.7, 0.95, "ceramic")
    p.F("util-shelf", "closet-shelving", "Laundry shelving", 9.985, 5.3, -90, 1.6, 0.55, 2.1, "oak-furniture")
    p.F("util-sink", "utility-sink", "Utility sink", 8.4, 6.0, 180, 0.6, 0.6, 1.15, "ceramic")

    # --- Great Room & Kitchen (clear x 0.11..10.29, z 6.46..11.89)
    # Compact kitchen along the north wall of the great room, facing the view.
    p.F("kit-fridge", "fridge", "Refrigerator", 0.65, 6.90, 0, 0.88, 0.72, 2.15, "smoked-metal")
    p.F("kit-sink", "kitchen-run", "Sink run & upper cabinets", 1.95, 6.86, 0, 1.6, 0.64, 0.92, "oak-furniture", variant="sink")
    p.F("kit-range", "range", "Range & flue", 3.25, 6.87, 0, 0.76, 0.66, 0.92, "smoked-metal", variant="range")
    p.F("kit-base", "kitchen-run", "Base cabinets", 4.15, 6.86, 0, 0.80, 0.64, 0.92, "oak-furniture", variant="base")
    # Wood stove on the east wall.
    p.F("great-stove", "fireplace", "Wood-burning stove", 10.01, 10.6, -90, 1.6, 0.5, 1.7, "rock")
    # Lounge facing the gable glass.
    p.rug("great-rug", "Wool rug", 7.4, 8.9, 3.2, 2.2)
    p.F("great-sofa", "sofa", "Wool sofa", 7.4, 6.965, 0, 2.4, 0.95, 0.86, "linen")
    p.F("great-coffee", "coffee-table", "Timber coffee table", 7.4, 8.5, 0, 1.1, 0.6, 0.40, "oak-furniture")
    p.F("great-armchair", "armchair", "Wool armchair", 9.5, 8.6, -90, 0.82, 0.84, 0.84, "linen-green")
    p.F("great-lamp", "floor-lamp", "Floor lamp", 5.9, 7.3, 0, 0.38, 0.38, 1.55, "smoked-metal")
    # Dining.
    p.F("dining-table", "dining-table", "Timber dining table", 3.0, 9.9, 0, 1.4, 0.8, 0.75, "oak-furniture")
    p.F("dining-chair-n", "dining-chair", "Dining chair", 3.0, 9.25, 0, 0.46, 0.48, 0.86, "oak-furniture")
    p.F("dining-chair-s", "dining-chair", "Dining chair", 3.0, 10.55, 180, 0.46, 0.48, 0.86, "oak-furniture")
    p.F("dining-bench", "dining-bench", "Dining bench", 4.2, 9.9, 90, 1.5, 0.36, 0.46, "oak-furniture")
    p.P("dining-pendant", "Dining pendant", 3.0, 9.9, 0.38, 0.38, 0.30, 2.02)
    p.plant("great-plant", 0.6, 11.4, 1.0)

    # --- Front view deck (x 0.4..10.0, z 12.0..15.6)
    p.deck("front-deck", "Front view deck", 0.4, 12.0, 10.0, 15.6, mat="deck-wood", railings=[
        {"a": [0.4, 12.11], "b": [0.4, 15.6]},
        {"a": [0.4, 15.6], "b": [4.2, 15.6]},
        {"a": [6.2, 15.6], "b": [10.0, 15.6]},
        {"a": [10.0, 15.6], "b": [10.0, 12.11]},
    ], steps={"x": 5.2, "z": 15.6, "width": 2.0, "count": 2, "depth": 0.30})
    p.F("deck-chair-a", "deck-chair", "View deck chair", 2.0, 13.2, 0, 0.60, 0.62, 0.82, "linen-green")
    p.F("deck-chair-b", "deck-chair", "View deck chair", 3.0, 13.2, 0, 0.60, 0.62, 0.82, "linen-green")
    p.F("deck-firepit", "firepit", "Stone firepit", 2.5, 14.6, 0, 1.1, 1.1, 0.38, "rock")
    p.F("deck-dining", "patio-dining", "Deck dining set", 7.4, 13.6, 0, 2.0, 1.6, 0.76, "oak-furniture")
    p.plant("deck-plant", 0.8, 15.1, 0.9)

    # --- Steep A-frame roof, ridge along z (front-to-back).
    p.roof("roof-aframe", "gable", [0.0, 0.0, 10.4, 12.0], 3.30, 3.30 + 1.0 * 5.2,
           ridge_axis="z", overhang=0.7, gable_overhang=0.5, material="standing-seam", soffit="cedar")

    # --- Cameras
    p.standard_cameras(5.2, 6.0, 10.4, 12.0,
                       [1.9, FLOOR_Y + EYE, 8.0], [7.0, 1.5, 10.6],
                       [6.4, FLOOR_Y + EYE, 8.0], [5.2, 1.6, 11.8], extra_out=3.0)
    # Keep the exterior cameras inside the forest clearing (radius 16) so trees never block the house.
    for cam in p.cameras:
        if cam["id"] == "cam-approach":
            cam["position"] = [-7.5, 5.5, 12.5]
            cam["target"] = [4.0, 2.2, 8.7]
            cam["fov"] = 60.0
        elif cam["id"] == "cam-deck":
            cam["position"] = [-7.0, 2.8, 12.2]
            cam["target"] = [4.2, 2.2, 8.8]
            cam["fov"] = 58.0
        elif cam["id"] == "cam-cutaway":
            cam["position"] = [-7.0, 2.8, 12.2]
            cam["target"] = [4.2, 2.2, 8.8]
            cam["fov"] = 58.0
        elif cam["id"] == "cam-build":
            cam["position"] = [-6.5, 8.6, 13.0]
            cam["target"] = [4.6, 1.8, 8.2]
            cam["fov"] = 56.0
    p.site = {
        "radius": 46.0, "treeCount": 60, "seed": 47, "clearingRadius": 16.0,
        "path": {"start": [5.2, 16.0], "end": [5.4, 26.0], "width": 1.4},
    }
    p.meta["footprintLabel"] = "34 × 39 ft"
    return p


def main():
    p = build_aframe()
    print("wrote", p.write())


if __name__ == "__main__":
    main()
