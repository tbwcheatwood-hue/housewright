#!/usr/bin/env python3
"""Generator: Desert Courtyard Ranch (~1,950 sq ft, 3 bed / 2 bath, U-plan around patio)."""
import importlib.util
import os

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("hw2a_base", os.path.join(HERE, "2a_build_houses.py"))
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
Plan = base.Plan
FLOOR_Y, EYE = base.FLOOR_Y, base.EYE


def build_ranch():
    p = Plan(
        "desert-courtyard-ranch", "Desert Courtyard Ranch",
        "Three bedrooms · two baths · one story",
        "A U-shaped hacienda ranch wrapping a sheltered central patio with a shaded loggia pergola, a great room wing, a private bedroom wing and a guest-office wing.", 
        "Desert Hacienda", "desert_hacienda", "desert_mesa",
    )
    # U-shaped footprint: north bar z 0..5.2, west arm x 0..6.4 and east arm x 15..22 for z 5.2..10.8.
    p.room_rect("primary", 0.0, 0.0, 5.2, 5.2)
    p.room_rect("hallw", 5.2, 0.0, 6.4, 10.8)
    p.room_rect("pbath", 6.4, 0.0, 8.6, 2.6)
    p.room_rect("wic", 6.4, 2.6, 8.6, 5.2)
    p.room_rect("great", 8.6, 0.0, 15.0, 5.2)
    p.room_rect("halle", 15.0, 0.0, 16.2, 10.8)
    p.room_rect("guest", 16.2, 0.0, 22.0, 5.2)
    p.room_rect("bed2", 0.0, 5.2, 5.2, 10.8)
    p.room_rect("office", 16.2, 5.2, 22.0, 8.0)
    p.room_rect("bath2", 16.2, 8.0, 19.2, 10.8)
    p.room_rect("laundry", 19.2, 8.0, 22.0, 10.8)

    p.define_room("primary", "room-primary", "Primary Bedroom", "oak-floor")
    p.define_room("hallw", "room-hallw", "West Gallery", "terracotta")
    p.define_room("pbath", "room-pbath", "Primary Bath", "bath-tile")
    p.define_room("wic", "room-wic", "Walk-in Closet", "oak-floor")
    p.define_room("great", "room-great", "Great Room & Kitchen", "terracotta", seed=[12.6, 3.9])
    p.define_room("halle", "room-halle", "East Gallery", "terracotta")
    p.define_room("guest", "room-guest", "Guest Bedroom", "oak-floor")
    p.define_room("bed2", "room-bed2", "Bedroom 2", "oak-floor")
    p.define_room("office", "room-office", "Studio Office", "oak-floor")
    p.define_room("bath2", "room-bath2", "Bath 2", "bath-tile")
    p.define_room("laundry", "room-laundry", "Laundry", "bath-tile")
    p.build_walls_and_rooms()

    # --- Exterior openings
    # North wall z=0
    p.opening("h", 0.0, 2.6, "window", 1.6, 1.35, 0.85, "Primary bedroom north window")
    p.opening("h", 0.0, 7.5, "window", 0.8, 0.70, 1.40, "Primary bath north window")
    p.opening("h", 0.0, 9.6, "window", 1.0, 1.35, 0.85, "Great room north window")
    p.opening("h", 0.0, 12.2, "window", 1.4, 1.10, 1.05, "Kitchen sink window")
    p.opening("h", 0.0, 17.6, "window", 1.4, 1.35, 0.85, "Guest bedroom north window west")
    p.opening("h", 0.0, 20.6, "window", 1.4, 1.35, 0.85, "Guest bedroom north window east")
    # West wall x=0 (z 0..10.8)
    p.opening("v", 0.0, 2.6, "window", 1.2, 1.35, 0.85, "Primary bedroom west window")
    p.opening("v", 0.0, 8.0, "window", 1.4, 1.35, 0.85, "Bedroom 2 west window")
    # East wall x=22 (z 0..10.8)
    p.opening("v", 22.0, 2.6, "window", 1.2, 1.35, 0.85, "Guest bedroom east window")
    p.opening("v", 22.0, 6.6, "window", 1.2, 1.35, 0.85, "Studio office east window")
    # South walls z=10.8
    p.opening("h", 10.8, 2.6, "window", 1.4, 1.35, 0.85, "Bedroom 2 south window")
    p.opening("h", 10.8, 17.4, "window", 1.0, 0.70, 1.35, "Bath 2 south window")
    p.opening("h", 10.8, 20.5, "window", 0.8, 0.80, 1.25, "Laundry south window")
    # Courtyard-facing exterior walls
    p.opening("v", 6.4, 6.4, "window", 0.8, 1.10, 1.00, "West gallery courtyard window")
    p.opening("v", 6.4, 9.0, "door", 0.90, 2.10, 0.02, "West gallery courtyard door", hinge="end")
    p.opening("h", 5.2, 11.2, "slider", 3.2, 2.35, 0.03, "Great room sliders to patio")
    p.opening("h", 5.2, 13.9, "window", 1.0, 1.35, 0.85, "Great room patio window")
    p.opening("v", 15.0, 6.6, "window", 0.8, 1.10, 1.00, "East gallery courtyard window")
    p.opening("v", 15.0, 9.0, "door", 0.90, 2.10, 0.02, "East gallery courtyard door", hinge="end")
    # --- Interior openings
    p.opening("v", 5.2, 2.6, "door", 0.90, 2.10, 0.0, "Primary bedroom door")
    p.opening("v", 5.2, 8.0, "door", 0.90, 2.10, 0.0, "Bedroom 2 door", hinge="end")
    p.opening("v", 6.4, 1.3, "door", 0.80, 2.10, 0.0, "Primary bath door", hinge="end")
    p.opening("v", 6.4, 3.9, "door", 0.80, 2.10, 0.0, "Walk-in closet door")
    p.opening("v", 15.0, 2.6, "opening", 1.40, 2.25, 0.0, "Great room to gallery opening")
    p.opening("v", 16.2, 2.4, "door", 0.90, 2.10, 0.0, "Guest bedroom door")
    p.opening("v", 16.2, 6.6, "door", 0.90, 2.10, 0.0, "Studio office door", hinge="end")
    p.opening("v", 16.2, 9.4, "door", 0.80, 2.10, 0.0, "Bath 2 door")
    p.opening("h", 8.0, 20.6, "door", 0.80, 2.10, 0.0, "Laundry door", hinge="end")

    # --- Primary Bedroom (clear x 0.11..4.74? inner east wall x=5.2 is 0.12 -> 5.14)
    p.rug("primary-rug", "Jute rug", 2.6, 2.0, 3.0, 2.2)
    p.F("primary-bed", "king-bed", "King bed with linen", 2.6, 1.16, 0, 1.93, 2.05, 0.55, "walnut")
    p.F("primary-night-a", "nightstand", "Oak nightstand", 1.32, 0.34, 0, 0.48, 0.40, 0.50, "oak-furniture")
    p.F("primary-night-b", "nightstand", "Oak nightstand", 3.88, 0.34, 0, 0.48, 0.40, 0.50, "oak-furniture")
    p.F("primary-dresser", "dresser", "Oak dresser", 1.2, 4.89, 180, 1.2, 0.46, 0.80, "oak-furniture")
    p.F("primary-lamp", "floor-lamp", "Floor lamp", 4.7, 4.6, 0, 0.38, 0.38, 1.55, "smoked-metal")
    p.plant("primary-plant", 4.6, 0.6, 0.7)
    # --- Primary Bath (clear x 6.46..8.49, z 0.11..2.54)
    p.F("pbath-shower", "shower", "Glass shower", 7.97, 0.58, 0, 1.0, 0.90, 2.10, "bath-tile")
    p.F("pbath-vanity", "vanity", "Oak vanity", 8.245, 1.85, -90, 0.80, 0.45, 0.86, "oak-furniture")
    p.F("pbath-toilet", "toilet", "Toilet", 6.9, 2.19, 180, 0.42, 0.68, 0.78, "ceramic")
    # --- Walk-in Closet (clear x 6.46..8.49, z 2.66..5.14)
    p.F("wic-shelving", "closet-shelving", "Closet shelving", 8.195, 3.9, -90, 1.8, 0.55, 2.10, "oak-furniture")

    # --- Great Room & Kitchen (clear x 8.66..14.89, z 0.11..5.09)
    p.F("kit-sink", "kitchen-run", "Sink run & upper cabinets", 11.6, 0.45, 0, 1.6, 0.64, 0.92, "oak-furniture", variant="sink")
    p.F("kit-range", "range", "Induction range & hood", 12.9, 0.45, 0, 0.76, 0.66, 0.92, "smoked-metal", variant="range")
    p.F("kit-fridge", "fridge", "Refrigerator", 14.3, 0.48, 0, 0.88, 0.72, 2.15, "smoked-metal")
    p.F("kit-island", "kitchen-island", "Kitchen island", 12.3, 2.2, 0, 2.0, 0.85, 0.93, "oak-furniture")
    for i, sx in enumerate([11.8, 12.3, 12.8]):
        p.F("kit-stool-%d" % (i + 1), "barstool", "Bar stool", sx, 2.905, 0, 0.42, 0.44, 1.0, "oak-furniture")
    p.P("kit-pendant-a", "Island pendant", 11.8, 2.2, 0.36, 0.36, 0.34, 2.0)
    p.P("kit-pendant-b", "Island pendant", 12.8, 2.2, 0.36, 0.36, 0.34, 2.0)
    # dining zone (north-west corner of great room)
    p.F("dining-table", "dining-table", "Mesquite dining table", 9.7, 1.35, 0, 1.4, 0.85, 0.75, "oak-furniture")
    p.F("dining-chair-n1", "dining-chair", "Dining chair", 9.35, 0.72, 0, 0.46, 0.48, 0.86, "oak-furniture")
    p.F("dining-chair-n2", "dining-chair", "Dining chair", 10.05, 0.72, 0, 0.46, 0.48, 0.86, "oak-furniture")
    p.F("dining-chair-s1", "dining-chair", "Dining chair", 9.35, 1.98, 180, 0.46, 0.48, 0.86, "oak-furniture")
    p.F("dining-chair-s2", "dining-chair", "Dining chair", 10.05, 1.98, 180, 0.46, 0.48, 0.86, "oak-furniture")
    p.rug("dining-rug", "Dining rug", 9.85, 1.4, 2.0, 1.7)
    p.P("dining-pendant", "Dining pendant", 9.7, 1.35, 0.40, 0.40, 0.32, 2.02)
    # living zone (west side, fireplace on west wall)
    p.F("living-fireplace", "fireplace", "Stucco fireplace with hearth", 8.955, 3.7, 90, 1.8, 0.55, 1.65, "concrete")
    p.rug("living-rug", "Jute rug", 10.3, 4.0, 2.6, 1.9)
    p.F("living-sofa", "sofa", "Oatmeal linen sofa", 11.0, 4.0, -90, 1.9, 0.95, 0.86, "linen")
    p.F("living-coffee", "coffee-table", "Oak coffee table", 9.7, 4.0, 90, 1.0, 0.50, 0.40, "oak-furniture")
    p.F("living-armchair", "armchair", "Leather armchair", 12.6, 4.2, -90, 0.82, 0.84, 0.84, "linen-green")
    p.F("living-lamp", "floor-lamp", "Floor lamp", 13.6, 4.4, 0, 0.38, 0.38, 1.55, "smoked-metal")
    p.plant("living-plant", 14.5, 4.4, 0.85)

    # --- Bedroom 2 (clear x 0.11..5.14, z 5.31..10.69)
    p.rug("bed2-rug", "Jute rug", 2.5, 8.9, 2.8, 2.0)
    p.F("bed2-bed", "bed", "Bed with linen", 2.5, 9.64, 180, 1.60, 2.05, 0.55, "walnut")
    p.F("bed2-night-a", "nightstand", "Oak nightstand", 1.35, 10.45, 180, 0.46, 0.40, 0.50, "oak-furniture")
    p.F("bed2-night-b", "nightstand", "Oak nightstand", 3.65, 10.45, 180, 0.46, 0.40, 0.50, "oak-furniture")
    p.F("bed2-dresser", "dresser", "Oak dresser", 4.89, 6.3, -90, 1.0, 0.46, 0.80, "oak-furniture")

    # --- Guest Bedroom (clear x 16.26..21.89, z 0.11..5.09)
    p.rug("guest-rug", "Jute rug", 18.6, 1.9, 2.6, 2.2)
    p.F("guest-bed", "bed", "Bed with linen", 18.6, 1.16, 0, 1.60, 2.05, 0.55, "walnut")
    p.F("guest-night-a", "nightstand", "Oak nightstand", 17.30, 0.34, 0, 0.46, 0.40, 0.50, "oak-furniture")
    p.F("guest-night-b", "nightstand", "Oak nightstand", 19.90, 0.34, 0, 0.46, 0.40, 0.50, "oak-furniture")
    p.F("guest-dresser", "dresser", "Oak dresser", 21.64, 4.2, -90, 1.0, 0.46, 0.80, "oak-furniture")
    p.F("guest-armchair", "armchair", "Guest armchair", 20.8, 1.6, -90, 0.82, 0.84, 0.84, "linen")
    p.plant("guest-plant", 21.3, 0.6, 0.75)

    # --- Studio Office (clear x 16.26..21.89, z 5.26..7.94)
    p.rug("office-rug", "Woven rug", 18.6, 6.7, 2.8, 1.7)
    p.F("office-desk", "workbench", "Mesquite studio desk", 18.4, 5.605, 0, 1.6, 0.65, 0.90, "oak-furniture")
    p.F("office-shelving", "closet-shelving", "Studio shelving", 21.0, 5.53, 0, 1.4, 0.50, 2.10, "oak-furniture")
    p.F("office-chair", "armchair", "Studio armchair", 20.3, 6.5, -90, 0.82, 0.84, 0.84, "linen-green")
    p.F("office-side", "side-table", "Side table", 21.45, 6.5, 0, 0.46, 0.46, 0.52, "oak-furniture")

    # --- Bath 2 (clear x 16.26..19.14, z 8.06..10.69)
    p.F("bath2-tub", "bathtub", "Tiled bath tub", 17.4, 10.31, 0, 1.65, 0.72, 0.58, "ceramic")
    p.F("bath2-vanity", "vanity", "Oak vanity", 18.87, 9.2, -90, 1.0, 0.50, 0.86, "oak-furniture")
    p.F("bath2-toilet", "toilet", "Toilet", 16.61, 8.55, 90, 0.42, 0.68, 0.78, "ceramic")
    # --- Laundry (clear x 19.26..21.89, z 8.06..10.69)
    p.F("laundry-washer", "washer", "Washer", 19.9, 10.32, 180, 0.68, 0.70, 0.95, "ceramic")
    p.F("laundry-dryer", "dryer", "Dryer", 20.62, 10.32, 180, 0.68, 0.70, 0.95, "ceramic")
    p.F("laundry-sink", "utility-sink", "Utility sink", 21.57, 9.0, -90, 0.60, 0.60, 1.15, "ceramic")

    # --- Courtyard patio deck (paving) with pergola loggia and seating
    p.deck("patio", "Courtyard patio", 6.4, 5.2, 15.0, 11.6, "paving", railings=[
        {"a": [6.4, 10.81], "b": [6.4, 11.6]},
        {"a": [6.4, 11.6], "b": [9.7, 11.6]},
        {"a": [11.7, 11.6], "b": [15.0, 11.6]},
        {"a": [15.0, 11.6], "b": [15.0, 10.81]},
    ], steps={"x": 10.7, "z": 11.6, "width": 2.0, "count": 2, "depth": 0.30})
    p.F("patio-pergola", "pergola", "Loggia pergola", 10.7, 7.3, 0, 4.2, 3.4, 2.6, "cedar", collision=False)
    p.F("patio-dining", "patio-dining", "Patio dining set", 10.7, 8.2, 0, 2.0, 1.6, 0.76, "oak-furniture")
    p.F("patio-firepit", "firepit", "Firepit", 12.9, 9.6, 0, 1.1, 1.1, 0.38, "rock")
    p.F("patio-chair-a", "deck-chair", "Deck chair", 12.9, 8.4, 0, 0.60, 0.62, 0.82, "linen-green")
    p.F("patio-chair-b", "deck-chair", "Deck chair", 14.05, 9.6, -90, 0.60, 0.62, 0.82, "linen-green")
    p.F("patio-chair-c", "deck-chair", "Deck chair", 11.75, 9.6, 90, 0.60, 0.62, 0.82, "linen-green")
    p.plant("patio-plant-a", 6.9, 10.9, 0.8)
    p.plant("patio-plant-b", 14.5, 10.9, 0.8)

    # --- Roofs: north bar plus two wings; the solver merges them with valleys.
    p.roof("roof-north", "gable", [0.0, 0.0, 22.0, 5.2], 3.30, 3.30 + 0.42 * (2.6 + 0.62), ridge_axis="x")
    p.roof("roof-west", "gable", [0.0, 5.2, 6.4, 10.8], 3.30, 3.30 + 0.42 * (3.2 + 0.62), ridge_axis="z")
    p.roof("roof-east", "gable", [15.0, 5.2, 22.0, 10.8], 3.30, 3.30 + 0.42 * (3.5 + 0.62), ridge_axis="z")

    # --- Cameras
    p.standard_cameras(11.0, 5.4, 22.0, 10.8,
                       [14.2, FLOOR_Y + EYE, 3.6], [12.6, 1.3, 0.9],
                       [10.85, FLOOR_Y + EYE, 2.5], [9.3, 1.1, 4.1], extra_out=2.0)
    # --- Site (desert_mesa)
    p.site = {
        "radius": 46.0, "treeCount": 16, "seed": 59, "clearingRadius": 18.5,
        "path": {"start": [10.7, 12.0], "end": [10.9, 24.0], "width": 2.0},
    }
    p.meta["footprintLabel"] = "72 × 36 ft"
    return p


def main():
    p = build_ranch()
    print("wrote", p.write())


if __name__ == "__main__":
    main()
