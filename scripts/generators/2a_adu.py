#!/usr/bin/env python3
"""Generator: Backyard ADU / Studio Casita (~580 sq ft, 1 bed / 1 bath)."""
import importlib.util
import os

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("hw2a_base", os.path.join(HERE, "2a_build_houses.py"))
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
Plan = base.Plan
FLOOR_Y, EYE = base.FLOOR_Y, base.EYE


def build_adu():
    p = Plan(
        "backyard-adu-casita", "Backyard ADU / Studio Casita",
        "One bedroom · one bath · one story",
        "A compact backyard casita with a galley kitchen, living nook, sliding glass patio doors, a bedroom alcove, a full bath with stacked laundry and a small cedar deck.", 
        "Backyard ADU", "craftsman_warm", "suburban_lawn",
    )
    # Footprint x 0..8.8, z 0..6.6.
    p.room_rect("living", 0.0, 0.0, 5.6, 6.6)
    p.room_rect("bed", 5.6, 0.0, 8.8, 3.2)
    p.room_rect("bath", 5.6, 3.2, 8.8, 6.6)

    p.define_room("living", "room-living", "Living & Galley Kitchen", "oak-floor")
    p.define_room("bed", "room-bed", "Bedroom Alcove", "oak-floor")
    p.define_room("bath", "room-bath", "Bath & Laundry", "bath-tile")
    p.build_walls_and_rooms()

    # --- Exterior openings
    p.opening("h", 0.0, 3.4, "window", 1.3, 1.35, 0.85, "Living north window")
    p.opening("h", 0.0, 7.2, "window", 1.3, 1.35, 0.85, "Bedroom alcove north window")
    p.opening("v", 0.0, 2.1, "window", 1.0, 1.00, 1.05, "Kitchen sink window")
    p.opening("h", 6.6, 2.6, "slider", 2.6, 2.35, 0.03, "Sliding glass patio doors")
    p.opening("h", 6.6, 4.6, "door", 0.90, 2.10, 0.02, "Casita entry door", hinge="end")
    p.opening("h", 6.6, 6.7, "window", 0.7, 0.70, 1.30, "Bath south window")
    p.opening("v", 8.8, 4.8, "window", 0.7, 0.70, 1.30, "Bath east window")
    # --- Interior openings
    p.opening("v", 5.6, 2.45, "opening", 1.20, 2.10, 0.0, "Bedroom alcove opening")
    p.opening("v", 5.6, 4.2, "door", 0.80, 2.10, 0.0, "Bath door", hinge="end")

    # --- Living & galley kitchen (clear x 0.11..5.54, z 0.11..6.49)
    p.F("kit-fridge", "fridge", "Refrigerator", 0.48, 0.85, 90, 0.88, 0.72, 2.15, "smoked-metal")
    p.F("kit-sink", "kitchen-run", "Galley sink run", 0.48, 2.10, 90, 1.30, 0.64, 0.92, "oak-furniture", variant="sink")
    p.F("kit-range", "range", "Induction range & hood", 0.49, 3.15, 90, 0.76, 0.66, 0.92, "smoked-metal", variant="range")
    p.F("kit-base", "kitchen-run", "Galley base cabinets", 0.47, 4.15, 90, 1.00, 0.64, 0.92, "oak-furniture", variant="base")
    p.F("living-sofa", "sofa", "Linen loveseat", 3.70, 0.56, 0, 1.80, 0.85, 0.86, "linen")
    p.rug("living-rug", "Jute rug", 3.70, 1.70, 2.40, 1.90)
    p.F("living-coffee", "coffee-table", "Oak coffee table", 3.70, 1.75, 0, 1.00, 0.55, 0.40, "oak-furniture")
    p.F("living-media", "media-console", "Media console and TV", 5.295, 5.50, -90, 1.50, 0.45, 1.55, "oak-furniture")
    p.F("dining-table", "dining-table", "Compact dining table", 2.20, 4.90, 0, 1.00, 0.75, 0.75, "oak-furniture")
    p.F("dining-chair-n", "dining-chair", "Dining chair", 2.20, 4.30, 0, 0.46, 0.48, 0.86, "oak-furniture")
    p.F("dining-chair-s", "dining-chair", "Dining chair", 2.20, 5.55, 180, 0.46, 0.48, 0.86, "oak-furniture")
    p.P("dining-pendant", "Dining pendant", 2.20, 4.90, 0.36, 0.36, 0.30, 2.02)
    p.plant("living-plant", 0.55, 6.0, 0.7)

    # --- Bedroom alcove (clear x 5.66..8.69, z 0.11..3.14)
    p.rug("bed-rug", "Jute rug", 7.25, 1.55, 2.00, 1.60)
    p.F("bed", "bed", "Bed with linen", 7.20, 1.125, 0, 1.50, 2.00, 0.55, "walnut")
    p.F("bed-night", "nightstand", "Oak nightstand", 8.38, 0.34, 0, 0.46, 0.40, 0.50, "oak-furniture")
    p.F("bed-closet", "closet-shelving", "Closet shelving", 8.42, 2.35, -90, 1.20, 0.50, 2.10, "oak-furniture")
    # --- Bath & laundry (clear x 5.66..8.69, z 3.26..6.49)
    p.F("bath-shower", "shower", "Glass shower", 8.12, 3.73, 0, 1.10, 0.90, 2.10, "bath-tile")
    p.F("bath-washer", "washer", "Washer", 6.00, 3.63, 0, 0.68, 0.70, 0.95, "ceramic")
    p.F("bath-dryer", "dryer", "Dryer", 6.72, 3.63, 0, 0.68, 0.70, 0.95, "ceramic")
    p.F("bath-vanity", "vanity", "Oak vanity", 8.42, 5.50, -90, 0.90, 0.50, 0.86, "oak-furniture")
    p.F("bath-toilet", "toilet", "Toilet", 6.30, 6.14, 180, 0.42, 0.68, 0.78, "ceramic")

    # --- Small cedar deck
    p.deck("deck", "Cedar deck", 0.4, 6.6, 5.2, 8.8, "deck-wood", railings=[
        {"a": [0.4, 6.61], "b": [0.4, 8.8]},
        {"a": [0.4, 8.8], "b": [1.8, 8.8]},
        {"a": [3.4, 8.8], "b": [5.2, 8.8]},
        {"a": [5.2, 8.8], "b": [5.2, 6.61]},
    ], steps={"x": 2.6, "z": 8.8, "width": 1.6, "count": 2, "depth": 0.30})
    p.F("deck-chair", "deck-chair", "Deck chair", 3.90, 7.65, 0, 0.60, 0.62, 0.82, "linen-green")
    p.F("deck-side", "side-table", "Deck side table", 4.60, 7.65, 0, 0.40, 0.40, 0.46, "oak-furniture")
    p.plant("deck-plant", 0.85, 8.25, 0.75)

    # --- Roof
    p.roof("roof-main", "gable", [0.0, 0.0, 8.8, 6.6], 3.30, 3.30 + 0.5 * (3.3 + 0.62), ridge_axis="x")

    # --- Cameras
    p.standard_cameras(4.4, 3.3, 8.8, 6.6,
                       [3.90, FLOOR_Y + EYE, 4.35], [0.6, 1.2, 1.8],
                       [4.30, FLOOR_Y + EYE, 5.40], [3.5, 1.1, 1.2], extra_out=2.4)
    # --- Site (suburban_lawn)
    p.site = {
        "radius": 46.0, "treeCount": 34, "seed": 53, "clearingRadius": 14.0,
        "path": {"start": [2.6, 9.3], "end": [2.8, 27.0], "width": 2.2},
    }
    p.meta["footprintLabel"] = "29 × 22 ft"
    return p


def main():
    p = build_adu()
    print("wrote", p.write())


if __name__ == "__main__":
    main()
