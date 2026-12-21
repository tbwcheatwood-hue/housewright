#!/usr/bin/env python3
"""Generator: Coastal L-Shaped Glass House (~2,050 sq ft, 3 bed / 2.5 bath, 1 story).

L-shaped volume with wrap-around corner glazing and a deck that wraps the courtyard and west side:
a north bar (great room + kitchen, primary suite wing with walk-in closet and powder/laundry)
and an east wing (gallery hall, bedroom 2, shared bath 2, bedroom 3).
"""
import importlib.util
import os

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("hw2a_base", os.path.join(HERE, "2a_build_houses.py"))
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
Plan = base.Plan
FLOOR_Y, EYE = base.FLOOR_Y, base.EYE


def build_coastal():
    p = Plan(
        "coastal-l-glass-house", "Coastal L-Shaped Glass House",
        "Three bedrooms · two and a half baths · one story",
        "An L-shaped coastal house with panoramic corner glazing, a wrap-around deck, a chef's "
        "kitchen with an oversized island, a linked primary suite wing and two guest bedrooms.",
        "Coastal Modern", "modern_farmhouse", "coastal_meadow",
    )
    # North bar x 0..20, z 0..6. East wing x 12..20, z 6..15.6. Courtyard x 0..12, z 6..15.6.
    p.room_rect("great", 0.0, 0.0, 12.0, 6.0)
    p.room_rect("bed1", 12.0, 0.0, 17.2, 3.4)
    p.room_rect("bath1", 17.2, 0.0, 20.0, 3.4)
    p.room_rect("hall", 12.0, 3.4, 13.8, 6.0)
    p.room_rect("powder", 13.8, 3.4, 16.4, 6.0)
    p.room_rect("closet", 16.4, 3.4, 20.0, 6.0)
    p.room_rect("east_hall", 12.0, 6.0, 13.8, 15.6)
    p.room_rect("bed2", 13.8, 6.0, 20.0, 9.0)
    p.room_rect("bath2", 13.8, 9.0, 20.0, 11.6)
    p.room_rect("bed3", 13.8, 11.6, 20.0, 15.6)

    p.define_room("great", "room-great", "Great Room & Kitchen", "oak-floor")
    p.define_room("bed1", "room-bed1", "Primary Bedroom", "oak-floor")
    p.define_room("bath1", "room-bath1", "Primary Bath", "bath-tile")
    p.define_room("hall", "room-hall", "Suite Hall", "oak-floor")
    p.define_room("powder", "room-powder", "Powder & Laundry", "bath-tile")
    p.define_room("closet", "room-closet", "Walk-in Closet", "oak-floor")
    p.define_room("east_hall", "room-hall2", "Gallery Hall", "oak-floor")
    p.define_room("bed2", "room-bed2", "Bedroom 2", "oak-floor")
    p.define_room("bath2", "room-bath2", "Bath 2", "bath-tile")
    p.define_room("bed3", "room-bed3", "Bedroom 3", "oak-floor")
    p.build_walls_and_rooms()

    # --- Great room glazing: corner sliders on west and south, big windows on the north.
    p.opening("v", 0.0, 1.0, "window", 1.2, 1.3, 0.85, "Great room west window")
    p.opening("v", 0.0, 4.5, "slider", 2.4, 2.35, 0.03, "Great room west garden sliders")
    p.opening("h", 6.0, 2.0, "slider", 2.8, 2.35, 0.03, "Great room courtyard sliders")
    p.opening("h", 6.0, 6.0, "slider", 2.8, 2.35, 0.03, "Kitchen courtyard sliders")
    p.opening("h", 6.0, 9.6, "slider", 2.4, 2.35, 0.03, "Breakfast courtyard sliders")
    p.opening("h", 0.0, 2.6, "window", 1.8, 1.0, 1.05, "Great room north window")
    p.opening("h", 0.0, 9.6, "window", 1.4, 0.95, 1.05, "Kitchen sink window")
    # --- Primary wing exterior windows.
    p.opening("h", 0.0, 14.4, "window", 1.8, 1.35, 0.85, "Primary bedroom north window")
    p.opening("h", 0.0, 18.6, "window", 0.8, 0.8, 1.3, "Primary bath north window")
    p.opening("v", 20.0, 2.4, "window", 0.9, 0.9, 1.1, "Primary bath east window")
    p.opening("v", 20.0, 4.7, "window", 0.7, 0.7, 1.4, "Walk-in closet window")
    # --- East wing exterior glazing.
    p.opening("v", 20.0, 7.5, "window", 1.4, 1.35, 0.85, "Bedroom 2 east window")
    p.opening("v", 20.0, 10.0, "window", 0.9, 0.9, 1.2, "Bath 2 east window")
    p.opening("v", 20.0, 12.6, "window", 1.4, 1.35, 0.85, "Bedroom 3 east window")
    p.opening("h", 15.6, 16.8, "window", 1.8, 1.35, 0.85, "Bedroom 3 south window")
    p.opening("h", 15.6, 12.9, "window", 0.9, 1.2, 0.95, "Gallery hall south window")
    # --- Gallery hall on the courtyard side (x=12, z 6..15.6).
    p.opening("v", 12.0, 8.2, "door", 0.9, 2.1, 0.02, "Gallery hall deck door", hinge="end")
    p.opening("v", 12.0, 11.8, "window", 1.0, 1.2, 0.95, "Gallery hall courtyard window")
    p.opening("v", 12.0, 14.3, "window", 1.0, 1.2, 0.95, "Gallery hall courtyard window 2")

    # --- Interior openings and doors.
    p.opening("v", 12.0, 4.8, "opening", 1.2, 2.3, 0.0, "Great room to suite hall opening")
    p.opening("h", 3.4, 12.9, "door", 0.9, 2.1, 0.0, "Primary bedroom door", hinge="start")
    p.opening("v", 17.2, 1.5, "door", 0.8, 2.1, 0.0, "Primary bath door", hinge="start")
    p.opening("h", 3.4, 18.6, "door", 0.7, 2.1, 0.0, "Walk-in closet door", hinge="end")
    p.opening("v", 13.8, 4.9, "door", 0.8, 2.1, 0.0, "Powder and laundry door", hinge="start")
    p.opening("h", 6.0, 12.9, "opening", 1.2, 2.3, 0.0, "Suite hall to gallery hall")
    p.opening("v", 13.8, 7.6, "door", 0.9, 2.1, 0.0, "Bedroom 2 door", hinge="start")
    p.opening("v", 13.8, 10.3, "door", 0.8, 2.1, 0.0, "Bath 2 door", hinge="end")
    p.opening("v", 13.8, 13.6, "door", 0.9, 2.1, 0.0, "Bedroom 3 door", hinge="start")

    # --- Great Room & Kitchen (clear x 0.11..11.89, z 0.11..5.89)
    p.F("kit-fridge", "fridge", "Refrigerator", 11.2, 0.50, 0, 0.88, 0.72, 2.15, "smoked-metal")
    p.F("kit-sink", "kitchen-run", "Sink run & upper cabinets", 9.6, 0.46, 0, 2.0, 0.64, 0.92, "oak-furniture", variant="sink")
    p.F("kit-range", "range", "Range & hood", 8.0, 0.48, 0, 0.76, 0.66, 0.92, "smoked-metal", variant="range")
    p.F("kit-base", "kitchen-run", "Base cabinets", 6.7, 0.46, 0, 1.4, 0.64, 0.92, "oak-furniture", variant="base")
    p.F("kit-island", "kitchen-island", "Oversized chef's island", 8.9, 2.55, 0, 3.4, 1.1, 0.93, "oak-furniture")
    p.F("kit-stool-a", "barstool", "Barstool", 7.8, 3.35, 180, 0.44, 0.44, 1.0, "oak-furniture")
    p.F("kit-stool-b", "barstool", "Barstool", 8.9, 3.35, 180, 0.44, 0.44, 1.0, "oak-furniture")
    p.F("kit-stool-c", "barstool", "Barstool", 10.0, 3.35, 180, 0.44, 0.44, 1.0, "oak-furniture")
    p.P("kit-pendant-a", "Island pendant", 7.9, 2.55, 0.36, 0.36, 0.34, 1.95)
    p.P("kit-pendant-b", "Island pendant", 8.9, 2.55, 0.36, 0.36, 0.34, 1.95)
    p.P("kit-pendant-c", "Island pendant", 9.9, 2.55, 0.36, 0.36, 0.34, 1.95)
    # Lounge.
    p.rug("living-rug", "Woven rug", 2.9, 3.3, 4.0, 2.4)
    p.F("living-sectional", "sectional-sofa", "Linen sectional sofa", 2.6, 1.25, 0, 3.0, 2.1, 0.86, "linen")
    p.F("living-coffee", "coffee-table", "Oak coffee table", 2.9, 3.2, 0, 1.2, 0.6, 0.40, "oak-furniture")
    p.F("living-armchair", "armchair", "Linen armchair", 4.95, 3.6, -90, 0.82, 0.84, 0.84, "linen-green")
    p.F("living-lamp", "floor-lamp", "Floor lamp", 0.55, 0.6, 0, 0.38, 0.38, 1.55, "smoked-metal")
    # Dining.
    p.F("dining-table", "dining-table", "Oak dining table", 3.1, 4.75, 0, 1.6, 0.85, 0.75, "oak-furniture")
    p.F("dining-chair-n", "dining-chair", "Dining chair", 3.1, 4.05, 0, 0.46, 0.48, 0.86, "oak-furniture")
    p.F("dining-chair-s", "dining-chair", "Dining chair", 3.1, 5.45, 180, 0.46, 0.48, 0.86, "oak-furniture")
    p.F("dining-bench", "dining-bench", "Dining bench", 4.3, 4.75, 90, 1.4, 0.36, 0.46, "oak-furniture")
    p.P("dining-pendant", "Dining pendant", 3.1, 4.75, 0.38, 0.38, 0.30, 2.02)
    p.plant("great-plant", 11.3, 4.6, 0.8)

    # --- Primary Bedroom (clear x 12.11..17.14, z 0.11..3.34)
    p.rug("bed1-rug", "Wool rug", 14.4, 2.0, 3.0, 2.0)
    p.F("bed1-bed", "king-bed", "King bed with linen", 14.4, 1.15, 0, 1.93, 2.05, 0.55, "walnut")
    p.F("bed1-night-a", "nightstand", "Nightstand", 12.8, 0.36, 0, 0.46, 0.40, 0.50, "oak-furniture")
    p.F("bed1-night-b", "nightstand", "Nightstand", 16.0, 0.36, 0, 0.46, 0.40, 0.50, "oak-furniture")
    p.F("bed1-dresser", "dresser", "Dresser", 16.3, 3.08, 180, 1.0, 0.46, 0.8, "oak-furniture")

    # --- Primary Bath (clear x 17.26..19.89, z 0.11..3.34)
    p.F("bath1-vanity", "double-vanity", "Double vanity", 18.3, 0.415, 0, 1.8, 0.55, 0.9, "oak-furniture")
    p.F("bath1-toilet", "toilet", "Toilet", 19.52, 1.0, -90, 0.42, 0.68, 0.78, "ceramic")
    p.F("bath1-shower", "shower", "Glass shower", 17.95, 2.86, 180, 1.2, 0.9, 2.1, "bath-tile")

    # --- Walk-in Closet (clear x 16.46..19.89, z 3.46..5.89)
    p.F("closet-shelf-a", "closet-shelving", "Closet shelving", 17.8, 5.585, 180, 2.4, 0.55, 2.1, "oak-furniture")
    p.F("closet-shelf-b", "closet-shelving", "Closet shelving", 16.765, 4.6, 90, 1.4, 0.55, 2.1, "oak-furniture")

    # --- Powder & Laundry (clear x 13.86..16.34, z 3.46..5.89)
    p.F("powder-vanity", "vanity", "Vanity", 14.3, 3.74, 0, 0.6, 0.5, 0.86, "oak-furniture")
    p.F("powder-toilet", "toilet", "Toilet", 15.97, 4.0, -90, 0.42, 0.68, 0.78, "ceramic")
    p.F("powder-washer", "washer", "Washer", 14.55, 5.51, 180, 0.68, 0.70, 0.95, "ceramic")
    p.F("powder-dryer", "dryer", "Dryer", 15.25, 5.51, 180, 0.68, 0.70, 0.95, "ceramic")

    # --- Suite Hall (clear x 12.06..13.74, z 3.46..5.89)
    p.plant("hall-plant", 12.35, 5.55, 0.45)

    # --- Bedroom 2 (clear x 13.86..19.89, z 6.06..8.89)
    p.rug("bed2-rug", "Woven rug", 16.2, 7.5, 2.6, 1.8)
    p.F("bed2-bed", "bed", "Bed with linen", 16.2, 7.105, 0, 1.7, 2.05, 0.55, "oak-furniture")
    p.F("bed2-night-a", "nightstand", "Nightstand", 14.6, 6.35, 0, 0.46, 0.40, 0.50, "oak-furniture")
    p.F("bed2-night-b", "nightstand", "Nightstand", 17.6, 6.35, 0, 0.46, 0.40, 0.50, "oak-furniture")
    p.F("bed2-dresser", "dresser", "Dresser", 18.6, 8.63, 180, 1.0, 0.46, 0.8, "oak-furniture")

    # --- Bath 2 (clear x 13.86..19.89, z 9.06..11.54)
    p.F("bath2-vanity", "double-vanity", "Double vanity", 14.9, 9.365, 0, 1.8, 0.55, 0.9, "oak-furniture")
    p.F("bath2-shower", "shower", "Glass shower", 14.9, 11.06, 180, 1.2, 0.9, 2.1, "bath-tile")
    p.F("bath2-toilet", "toilet", "Toilet", 19.52, 10.0, -90, 0.42, 0.68, 0.78, "ceramic")
    p.F("bath2-tub", "freestanding-tub", "Freestanding tub", 17.6, 11.11, 180, 1.7, 0.8, 0.6, "ceramic")

    # --- Bedroom 3 (clear x 13.86..19.89, z 11.66..15.49)
    p.rug("bed3-rug", "Woven rug", 15.5, 13.4, 3.0, 2.0)
    p.F("bed3-bed", "bed", "Bed with linen", 15.5, 12.705, 0, 1.7, 2.05, 0.55, "oak-furniture")
    p.F("bed3-night-a", "nightstand", "Nightstand", 14.1, 11.95, 0, 0.46, 0.40, 0.50, "oak-furniture")
    p.F("bed3-night-b", "nightstand", "Nightstand", 16.9, 11.95, 0, 0.46, 0.40, 0.50, "oak-furniture")
    p.F("bed3-dresser", "dresser", "Dresser", 19.63, 13.9, -90, 1.1, 0.46, 0.8, "oak-furniture")
    p.F("bed3-armchair", "armchair", "Reading chair", 18.3, 14.8, 0, 0.82, 0.84, 0.84, "linen")

    # --- Gallery Hall (clear x 12.11..13.74, z 6.06..15.49)
    p.plant("east-hall-plant", 12.5, 14.95, 0.5)

    # --- Deck wrap: courtyard deck (x 0..12, z 6..15.6) + west wrap deck (x -2.2..0, z 2..15.6)
    p.deck("courtyard-deck", "Courtyard deck", 0.0, 6.0, 12.0, 15.6, mat="deck-wood", railings=[
        {"a": [0.0, 15.6], "b": [4.4, 15.6]},
        {"a": [6.4, 15.6], "b": [12.0, 15.6]},
    ], steps={"x": 5.4, "z": 15.6, "width": 2.0, "count": 2, "depth": 0.30})
    p.deck("west-wrap-deck", "West wrap deck", -2.2, 2.0, 0.0, 15.6, mat="deck-wood", railings=[
        {"a": [-2.2, 2.0], "b": [-2.2, 15.6]},
        {"a": [-2.2, 2.0], "b": [0.0, 2.0]},
        {"a": [-2.2, 15.6], "b": [0.0, 15.6]},
    ])
    # Courtyard furniture.
    p.F("patio-dining", "patio-dining", "Outdoor dining set", 4.2, 11.0, 0, 2.0, 1.6, 0.76, "oak-furniture")
    p.F("patio-firepit", "firepit", "Stone firepit", 8.6, 12.6, 0, 1.1, 1.1, 0.38, "rock")
    p.F("patio-chair-a", "deck-chair", "Deck chair", 8.6, 11.2, 0, 0.60, 0.62, 0.82, "linen-green")
    p.F("patio-chair-b", "deck-chair", "Deck chair", 9.95, 12.6, -90, 0.60, 0.62, 0.82, "linen-green")
    p.F("patio-pergola", "pergola", "Shaded pergola", 8.8, 8.6, 0, 3.2, 2.4, 2.7, "oak-furniture", collision=False)
    p.plant("patio-plant-a", 0.6, 6.8, 0.9)
    p.plant("patio-plant-b", 11.3, 14.9, 0.8)
    # West wrap deck furniture (x -2.2..0).
    p.F("wrap-chair-a", "deck-chair", "Wrap deck chair", -1.2, 4.2, 90, 0.60, 0.62, 0.82, "linen-green")
    p.F("wrap-chair-b", "deck-chair", "Wrap deck chair", -1.2, 8.0, 90, 0.60, 0.62, 0.82, "linen-green")
    p.F("wrap-side", "side-table", "Deck side table", -1.2, 6.1, 0, 0.46, 0.46, 0.52, "oak-furniture")
    p.plant("wrap-plant", -1.85, 2.6, 0.8)

    # --- L-shaped roof: two intersecting gables merged by the solver.
    p.roof("roof-north", "gable", [0.0, 0.0, 20.0, 6.0], 3.30, 3.30 + 0.5 * 3.0,
           ridge_axis="x", overhang=0.75, gable_overhang=0.6, soffit="cedar")
    p.roof("roof-east", "gable", [12.0, 6.0, 20.0, 15.6], 3.30, 3.30 + 0.5 * 4.0,
           ridge_axis="z", overhang=0.75, gable_overhang=0.6, soffit="cedar")

    # --- Cameras
    p.standard_cameras(10.0, 7.8, 20.0, 15.6,
                       [6.4, FLOOR_Y + EYE, 4.4], [3.4, 1.45, 1.4],
                       [5.9, FLOOR_Y + EYE, 1.4], [3.0, 1.4, 6.0], extra_out=3.0)
    p.site = {
        "radius": 46.0, "treeCount": 24, "seed": 61, "clearingRadius": 18.0,
        "path": {"start": [5.4, 16.1], "end": [5.6, 25.5], "width": 2.0},
    }
    p.meta["footprintLabel"] = "66 × 51 ft"
    return p


def main():
    p = build_coastal()
    print("wrote", p.write())


if __name__ == "__main__":
    main()
