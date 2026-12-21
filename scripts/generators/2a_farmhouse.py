#!/usr/bin/env python3
"""Generator: Modern Farmhouse (~2,200 sq ft, 3 bed / 2.5 bath, wrap-around porch)."""
import importlib.util
import os

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("hw2a_base", os.path.join(HERE, "2a_build_houses.py"))
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
Plan = base.Plan
FLOOR_Y, EYE = base.FLOOR_Y, base.EYE


def build_farmhouse():
    p = Plan(
        "modern-farmhouse", "Modern Farmhouse",
        "Three bedrooms · two and a half baths · one story",
        "A white board-and-batten farmhouse with an open great room and oversized kitchen island, a walk-in pantry, a mudroom with laundry, split bedrooms and a wrap-around porch.", 
        "Modern Farmhouse", "modern_farmhouse", "coastal_meadow",
    )
    # Footprint: main body x 0..22.4, z 0..10.4 (SW notch x0..5.6, z8.4..10.4 is the wrap porch).
    p.room_rect("primary", 0.0, 0.0, 5.6, 5.4)
    p.room_rect("pbath", 0.0, 5.4, 3.0, 8.4)
    p.room_rect("wic", 3.0, 5.4, 5.6, 8.4)
    p.room_rect("great", 5.6, 0.0, 16.4, 7.4)
    p.room_rect("great", 5.6, 7.4, 11.4, 10.4)
    p.room_rect("mud", 11.4, 7.4, 14.0, 10.4)
    p.room_rect("pantry", 14.0, 7.4, 16.4, 9.0)
    p.room_rect("powder", 14.0, 9.0, 16.4, 10.4)
    p.room_rect("hall", 16.4, 4.2, 22.4, 5.4)
    p.room_rect("bed2", 16.4, 0.0, 22.4, 4.2)
    p.room_rect("bed3", 16.4, 5.4, 19.2, 10.4)
    p.room_rect("bath2", 19.2, 5.4, 22.4, 10.4)

    p.define_room("primary", "room-primary", "Primary Bedroom", "oak-floor")
    p.define_room("pbath", "room-pbath", "Primary Bath", "bath-tile")
    p.define_room("wic", "room-wic", "Walk-in Closet", "oak-floor")
    p.define_room("great", "room-great", "Great Room & Kitchen", "oak-floor", seed=[8.8, 3.2])
    p.define_room("mud", "room-mud", "Mudroom & Laundry", "oak-floor")
    p.define_room("pantry", "room-pantry", "Walk-in Pantry", "oak-floor")
    p.define_room("powder", "room-powder", "Powder Room", "bath-tile")
    p.define_room("hall", "room-hall", "Hall", "oak-floor")
    p.define_room("bed2", "room-bed2", "Bedroom 2", "oak-floor")
    p.define_room("bed3", "room-bed3", "Bedroom 3", "oak-floor")
    p.define_room("bath2", "room-bath2", "Bath 2", "bath-tile")
    p.build_walls_and_rooms()

    # --- Exterior openings
    # North wall z=0 (x 0..22.4)
    p.opening("h", 0.0, 1.8, "window", 1.6, 1.35, 0.85, "Primary north window west")
    p.opening("h", 0.0, 4.0, "window", 1.2, 1.35, 0.85, "Primary north window east")
    p.opening("h", 0.0, 7.2, "window", 1.6, 1.50, 0.80, "Great room north window west")
    p.opening("h", 0.0, 10.4, "window", 1.6, 1.50, 0.80, "Great room north window east")
    p.opening("h", 0.0, 15.0, "window", 1.6, 1.20, 1.05, "Kitchen north window")
    p.opening("h", 0.0, 18.2, "window", 1.6, 1.35, 0.85, "Bedroom 2 north window west")
    p.opening("h", 0.0, 20.8, "window", 1.2, 1.35, 0.85, "Bedroom 2 north window east")
    # South wall z=10.4 (x 5.6..22.4)
    p.opening("h", 10.4, 8.4, "slider", 3.2, 2.35, 0.03, "Great room sliders to porch")
    p.opening("h", 10.4, 12.7, "door", 0.90, 2.10, 0.02, "Mudroom porch door", hinge="end")
    p.opening("h", 10.4, 15.2, "window", 0.8, 0.80, 1.20, "Powder room window")
    p.opening("h", 10.4, 17.8, "window", 1.3, 1.35, 0.85, "Bedroom 3 south window")
    p.opening("h", 10.4, 20.9, "window", 1.2, 1.00, 1.20, "Bath 2 south window")
    # West wall x=0 (z 0..8.4)
    p.opening("v", 0.0, 1.6, "window", 1.2, 1.35, 0.85, "Primary west window north")
    p.opening("v", 0.0, 4.2, "window", 1.0, 1.35, 0.85, "Primary west window south")
    p.opening("v", 0.0, 6.8, "window", 0.8, 0.70, 1.40, "Primary bath west window")
    # East wall x=22.4 (z 0..10.4)
    p.opening("v", 22.4, 2.1, "window", 1.2, 1.35, 0.85, "Bedroom 2 east window")
    p.opening("v", 22.4, 7.8, "window", 1.0, 1.00, 1.20, "Bath 2 east window")
    # SW notch walls: pbath/wic south wall z=8.4 (x 0..5.6) and exterior x=5.6 (z 8.4..10.4)
    p.opening("h", 8.4, 1.5, "window", 0.8, 0.70, 1.40, "Primary bath south window")
    p.opening("h", 8.4, 4.3, "window", 0.8, 0.70, 1.40, "Closet south window")
    # --- Interior openings
    # Primary suite wing
    p.opening("v", 5.6, 4.4, "door", 0.90, 2.10, 0.0, "Primary bedroom door", hinge="end")
    p.opening("h", 5.4, 1.5, "door", 0.80, 2.10, 0.0, "Primary bath door")
    p.opening("v", 3.0, 6.9, "door", 0.80, 2.10, 0.0, "Walk-in closet door", hinge="end")
    # Great room east wall x=16.4: opening to hall at z=4.8 (segment z 4.2..5.4)
    p.opening("v", 16.4, 4.8, "door", 0.90, 2.10, 0.0, "Hall doorway")
    # Hall / bedrooms
    p.opening("h", 4.2, 19.0, "door", 0.90, 2.10, 0.0, "Bedroom 2 door")
    p.opening("h", 5.4, 17.8, "door", 0.90, 2.10, 0.0, "Bedroom 3 door")
    p.opening("h", 5.4, 20.8, "door", 0.80, 2.10, 0.0, "Bath 2 door", hinge="end")
    # Service strip
    p.opening("v", 11.4, 8.9, "door", 0.90, 2.10, 0.0, "Mudroom to great room door")
    p.opening("v", 14.0, 9.7, "door", 0.80, 2.10, 0.0, "Powder room door", hinge="end")
    p.opening("h", 7.4, 15.2, "door", 0.80, 2.10, 0.0, "Pantry door")

    # --- Great Room & Kitchen (open area)
    # Living zone (west): media console on west wall x=5.6, sofa facing it, coffee table, rug
    p.F("living-media", "media-console", "Media console and TV", 5.905, 2.2, 90, 1.8, 0.45, 1.55, "oak-furniture")
    p.F("living-rug", "rug", "Woven rug", 7.4, 2.2, 0, 2.8, 2.6, 0.012, "rug-jute", False, 0.006)
    p.F("living-sofa", "sofa", "Linen sofa", 8.5, 2.2, -90, 2.4, 0.95, 0.86, "linen")
    p.F("living-coffee", "coffee-table", "Oak coffee table", 7.15, 2.2, 90, 1.1, 0.62, 0.40, "oak-furniture")
    p.F("living-side", "side-table", "Oak side table", 9.30, 2.2, 0, 0.46, 0.46, 0.52, "oak-furniture")
    p.plant("living-plant", 10.9, 3.9, 0.9)
    # Entry / south sitting cell
    p.F("entry-chair", "armchair", "Linen armchair", 6.3, 9.2, 90, 0.82, 0.84, 0.84, "linen-green")
    p.F("entry-side", "side-table", "Oak side table", 6.3, 8.35, 0, 0.44, 0.44, 0.50, "oak-furniture")
    p.plant("entry-plant", 11.0, 10.0, 0.7)
    # Dining zone
    p.F("dining-table", "dining-table", "Linen dining table", 8.6, 5.3, 0, 2.0, 1.0, 0.75, "oak-furniture")
    for i, dx in enumerate([8.1, 8.6, 9.1]):
        p.F("dining-chair-n%d" % (i + 1), "dining-chair", "Dining chair", dx, 4.60, 0, 0.46, 0.48, 0.86, "oak-furniture")
        p.F("dining-chair-s%d" % (i + 1), "dining-chair", "Dining chair", dx, 6.00, 180, 0.46, 0.48, 0.86, "oak-furniture")
    p.rug("dining-rug", "Dining rug", 8.6, 5.3, 3.0, 2.2)
    p.P("dining-pendant", "Dining pendant", 8.6, 5.3, 0.42, 0.42, 0.32, 2.05)
    # Kitchen zone (east): north fridge, east wall sink/range/base, oversized island + 4 barstools
    p.F("kitchen-fridge", "fridge", "Refrigerator", 15.5, 0.48, 0, 0.88, 0.72, 2.15, "smoked-metal")
    p.F("kitchen-sink", "kitchen-run", "Sink run & upper cabinets", 15.98, 2.0, -90, 1.6, 0.64, 0.92, "oak-furniture", variant="sink")
    p.F("kitchen-range", "range", "Induction range & hood", 15.98, 3.25, -90, 0.76, 0.66, 0.92, "smoked-metal", variant="range")
    p.F("kitchen-base", "kitchen-run", "Base cabinets", 15.96, 4.4, -90, 1.2, 0.64, 0.92, "oak-furniture", variant="base")
    p.F("kitchen-island", "kitchen-island", "Oversized kitchen island", 12.9, 3.8, 0, 2.8, 1.1, 0.93, "oak-furniture")
    for i, sx in enumerate([11.95, 12.6, 13.25, 13.9]):
        p.F("kitchen-stool-%d" % (i + 1), "barstool", "Bar stool", sx, 4.63, 0, 0.42, 0.44, 1.0, "oak-furniture")
    p.P("kitchen-pendant-a", "Island pendant", 12.2, 3.8, 0.36, 0.36, 0.34, 2.0)
    p.P("kitchen-pendant-b", "Island pendant", 12.9, 3.8, 0.36, 0.36, 0.34, 2.0)
    p.P("kitchen-pendant-c", "Island pendant", 13.6, 3.8, 0.36, 0.36, 0.34, 2.0)

    # --- Primary Bedroom (clear x 0.11..5.54, z 0.11..5.34)
    p.rug("primary-rug", "Jute rug", 2.8, 1.85, 3.0, 2.3)
    p.F("primary-bed", "king-bed", "King bed with linen", 2.8, 1.16, 0, 1.93, 2.05, 0.55, "walnut")
    p.F("primary-night-a", "nightstand", "Oak nightstand", 1.52, 0.34, 0, 0.48, 0.40, 0.50, "oak-furniture")
    p.F("primary-night-b", "nightstand", "Oak nightstand", 4.08, 0.34, 0, 0.48, 0.40, 0.50, "oak-furniture")
    p.F("primary-dresser", "dresser", "Oak dresser", 5.27, 2.2, -90, 1.2, 0.46, 0.80, "oak-furniture")
    p.plant("primary-plant", 0.55, 4.85, 0.7)
    # --- Primary Bath (clear x 0.11..2.94, z 5.46..8.29)
    p.F("pbath-shower", "shower", "Glass shower", 2.32, 5.93, 0, 1.20, 0.90, 2.10, "bath-tile")
    p.F("pbath-vanity", "vanity", "Oak vanity", 0.38, 6.2, 90, 0.9, 0.50, 0.86, "oak-furniture")
    p.F("pbath-toilet", "toilet", "Toilet", 0.48, 6.98, 90, 0.42, 0.68, 0.78, "ceramic")
    p.F("pbath-tub", "freestanding-tub", "Freestanding tub", 1.6, 7.75, 0, 1.7, 0.80, 0.60, "ceramic")
    # --- Walk-in Closet (clear x 3.06..5.54, z 5.46..8.29)
    p.F("wic-shelving", "closet-shelving", "Closet shelving", 5.245, 6.9, -90, 1.8, 0.55, 2.10, "oak-furniture")

    # --- Mudroom & Laundry (clear x 11.46..13.94, z 7.46..10.29)
    p.F("mud-washer", "washer", "Washer", 12.0, 7.83, 0, 0.68, 0.70, 0.95, "ceramic")
    p.F("mud-dryer", "dryer", "Dryer", 12.72, 7.83, 0, 0.68, 0.70, 0.95, "ceramic")
    p.F("mud-sink", "utility-sink", "Utility sink", 13.45, 7.78, 0, 0.60, 0.60, 1.15, "ceramic")
    # --- Pantry (clear x 14.06..16.34, z 7.46..8.94)
    p.F("pantry-shelving-e", "closet-shelving", "Pantry shelving east", 16.045, 8.2, -90, 1.3, 0.50, 2.10, "oak-furniture")
    p.F("pantry-shelving-w", "closet-shelving", "Pantry shelving west", 14.355, 8.2, 90, 1.3, 0.50, 2.10, "oak-furniture")
    # --- Powder Room (clear x 14.06..16.34, z 9.06..10.29)
    p.F("powder-vanity", "vanity", "Powder vanity", 14.55, 9.29, 0, 0.60, 0.42, 0.86, "oak-furniture")
    p.F("powder-toilet", "toilet", "Toilet", 15.99, 9.9, -90, 0.42, 0.68, 0.78, "ceramic")

    # --- Bedroom 2 (clear x 16.46..22.29, z 0.11..4.14)
    p.rug("bed2-rug", "Jute rug", 19.0, 1.8, 2.6, 2.2)
    p.F("bed2-bed", "bed", "Bed with linen", 19.0, 1.16, 0, 1.60, 2.05, 0.55, "walnut")
    p.F("bed2-night-a", "nightstand", "Oak nightstand", 17.70, 0.34, 0, 0.46, 0.40, 0.50, "oak-furniture")
    p.F("bed2-night-b", "nightstand", "Oak nightstand", 20.30, 0.34, 0, 0.46, 0.40, 0.50, "oak-furniture")
    p.F("bed2-dresser", "dresser", "Oak dresser", 21.30, 3.90, 180, 1.1, 0.46, 0.80, "oak-furniture")
    # --- Bedroom 3 (clear x 16.46..19.14, z 5.46..10.29)
    p.rug("bed3-rug", "Jute rug", 17.6, 8.5, 1.9, 2.2)
    p.F("bed3-bed", "bed", "Bed with linen", 17.51, 8.6, 90, 1.60, 2.05, 0.55, "walnut")
    p.F("bed3-night", "nightstand", "Oak nightstand", 18.86, 9.9, 0, 0.46, 0.40, 0.50, "oak-furniture")
    p.F("bed3-dresser", "dresser", "Oak dresser", 18.89, 6.6, -90, 1.0, 0.46, 0.80, "oak-furniture")
    # --- Bath 2 (clear x 19.26..22.29, z 5.46..10.29)
    p.F("bath2-tub", "freestanding-tub", "Freestanding tub", 19.68, 8.4, 90, 1.7, 0.80, 0.60, "ceramic")
    p.F("bath2-shower", "shower", "Glass shower", 21.82, 6.4, -90, 1.20, 0.90, 2.10, "bath-tile")
    p.F("bath2-vanity", "double-vanity", "Double vanity", 19.555, 6.4, 90, 1.8, 0.55, 0.90, "oak-furniture")
    p.F("bath2-toilet", "toilet", "Toilet", 21.80, 9.94, 180, 0.42, 0.68, 0.78, "ceramic")

    # --- Wrap-around porch decks (three rectangles)
    p.deck("porch-front", "Front porch", 5.6, 10.4, 16.4, 13.0, "deck-wood", railings=[
        {"a": [5.6, 13.0], "b": [8.5, 13.0]},
        {"a": [10.7, 13.0], "b": [16.4, 13.0]},
        {"a": [16.4, 13.0], "b": [16.4, 10.41]},
    ], steps={"x": 9.6, "z": 13.0, "width": 2.2, "count": 3, "depth": 0.32})
    p.deck("porch-wrap", "Wrap porch", 0.0, 8.4, 5.6, 13.0, "deck-wood", railings=[
        {"a": [0.0, 8.41], "b": [0.0, 13.0]},
        {"a": [0.0, 13.0], "b": [5.6, 13.0]},
    ], steps=None)
    p.deck("porch-west", "West side porch", -1.8, 5.4, 0.0, 13.0, "deck-wood", railings=[
        {"a": [-1.8, 5.41], "b": [-1.8, 13.0]},
        {"a": [-1.8, 5.4], "b": [0.0, 5.4]},
        {"a": [-1.8, 13.0], "b": [0.0, 13.0]},
    ], steps=None)
    # Porch columns
    cols = [
        (8.25, 12.65), (10.95, 12.65), (6.0, 12.65), (13.0, 12.65), (16.05, 12.65),
        (0.35, 12.65), (2.9, 12.65), (5.35, 12.65),
        (-1.5, 5.75), (-1.5, 8.9), (-1.5, 12.55),
    ]
    for i, (cx, cz) in enumerate(cols):
        p.F("porch-column-%d" % (i + 1), "porch-column", "Porch column", cx, cz, 0, 0.30, 0.30, 2.70, "cedar")
    # Porch furniture
    p.F("porch-dining", "patio-dining", "Patio dining set", 12.8, 11.7, 0, 2.0, 1.6, 0.76, "oak-furniture")
    p.F("porch-chair-a", "deck-chair", "Deck chair", 7.15, 11.55, 0, 0.60, 0.62, 0.82, "linen-green")
    p.F("porch-chair-b", "deck-chair", "Deck chair", 7.95, 11.9, 180, 0.60, 0.62, 0.82, "linen-green")
    p.F("porch-firepit", "firepit", "Firepit", 2.5, 11.0, 0, 1.1, 1.1, 0.38, "rock")
    p.F("porch-chair-c", "deck-chair", "Deck chair", 1.45, 12.0, 0, 0.60, 0.62, 0.82, "linen-green")
    p.F("porch-chair-d", "deck-chair", "Deck chair", 3.55, 12.0, 0, 0.60, 0.62, 0.82, "linen-green")
    p.F("west-chair-a", "deck-chair", "Deck chair", -0.85, 7.4, 0, 0.60, 0.62, 0.82, "linen-green")
    p.F("west-chair-b", "deck-chair", "Deck chair", -0.85, 10.2, 0, 0.60, 0.62, 0.82, "linen-green")
    p.plant("porch-plant", 15.7, 10.8, 0.8)

    # --- Roofs
    p.roof("roof-main", "gable", [0.0, 0.0, 22.4, 10.4], 3.30, 3.30 + 0.5 * (5.2 + 0.62), ridge_axis="x")
    p.roof("roof-porch-front", "shed", [5.6, 10.4, 16.4, 13.35], 2.68, 3.16, slope_dir="+z", overhang=0.20)
    p.roof("roof-porch-wrap", "shed", [0.0, 8.4, 5.6, 13.35], 2.68, 3.16, slope_dir="+z", overhang=0.20)
    p.roof("roof-porch-west", "shed", [-2.0, 5.4, 0.0, 8.4], 2.68, 3.16, slope_dir="-x", overhang=0.20)

    # --- Cameras
    p.standard_cameras(11.2, 5.2, 22.4, 10.4,
                       [14.9, FLOOR_Y + EYE, 5.6], [15.2, 1.3, 2.2],
                       [10.4, FLOOR_Y + EYE, 3.9], [6.4, 1.3, 2.0], extra_out=3.6)
    # --- Site (coastal_meadow)
    p.site = {
        "radius": 46.0, "treeCount": 26, "seed": 47, "clearingRadius": 17.5,
        "path": {"start": [9.6, 13.4], "end": [9.8, 24.0], "width": 2.0},
    }
    p.meta["footprintLabel"] = "74 × 34 ft"
    return p


def main():
    p = build_farmhouse()
    print("wrote", p.write())


if __name__ == "__main__":
    main()
