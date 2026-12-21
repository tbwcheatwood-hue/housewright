#!/usr/bin/env python3
"""Narrow-Lot Urban Townhouse template generator (Wave 2B)."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from importlib import import_module
lib = import_module("2b_lib")
Project = lib.Project

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))


def main():
    p = Project(
        "narrow-urban-townhouse",
        "Narrow-Lot Urban Townhouse",
        "2 bedrooms · 2.5 baths · one story",
        "A narrow-lot brick townhouse with a front entry stoop, an attached tandem garage "
        "and home office, an open central kitchen and living core, a rear courtyard deck and "
        "high side windows for daylight.",
        "Urban Townhouse", "urban_brick", "urban_lot", "22 × 80 ft",
    )
    lv = p.level("main", "Main floor", 300, 2700)
    H = 3.0
    ext = p.ext_rect("main", -3.3, -12.4, 3.3, 12.0, height=H, ext="cedar", inn="plaster")
    n, e, s, w = ext["n"], ext["e"], ext["s"], ext["w"]

    # --- Interior walls.
    w_core_n = p.wall("main", (-3.3, -2.4), (3.3, -2.4), 0.12, "interior", "plaster", "plaster",
                      H, "Hall band / core wall")
    w_garage_e = p.wall("main", (0.4, 3.0), (0.4, 12.0), 0.12, "interior", "plaster", "plaster",
                        H, "Garage east wall")
    w_garage_n = p.wall("main", (-3.3, 3.0), (0.4, 3.0), 0.12, "interior", "plaster", "plaster",
                        H, "Garage north wall")
    w_hall_w = p.wall("main", (-0.6, -12.4), (-0.6, -2.4), 0.12, "interior", "plaster",
                      "plaster", H, "Bedroom hall west wall")
    w_hall_e = p.wall("main", (0.6, -12.4), (0.6, -2.4), 0.12, "interior", "plaster",
                      "plaster", H, "Bedroom hall east wall")
    w_west_1 = p.wall("main", (-3.3, -7.8), (-0.6, -7.8), 0.12, "interior", "plaster",
                      "plaster", H, "Primary bedroom / bath wall")
    w_west_2 = p.wall("main", (-3.3, -5.3), (-0.6, -5.3), 0.12, "interior", "plaster",
                      "plaster", H, "Primary bath / office wall")
    w_east_1 = p.wall("main", (0.6, -7.8), (3.3, -7.8), 0.12, "interior", "plaster",
                      "plaster", H, "Bedroom 2 / bath wall")
    w_east_2 = p.wall("main", (0.6, -5.3), (3.3, -5.3), 0.12, "interior", "plaster",
                      "plaster", H, "Hall bath / half bath wall")
    w_east_3 = p.wall("main", (0.6, -3.8), (3.3, -3.8), 0.12, "interior", "plaster",
                      "plaster", H, "Half bath / closet wall")

    # --- Exterior openings.
    # North wall (a=(-3.3,-12.4) -> b=(3.3,-12.4)).
    p.window(n, -1.95, 1.4, 1.2, 0.8, "Primary bedroom north window")
    p.window(n, 1.95, 1.4, 1.2, 0.8, "Bedroom 2 north window")
    p.door(n, 0.0, 0.9, 2.1, label="Rear courtyard door", hinge="start")
    # South wall (a=(-3.3,12.0) -> b=(3.3,12.0)).
    p.gap(s, -1.45, 2.6, 2.2, label="Tandem garage opening")
    p.door(s, 1.85, 1.0, 2.1, label="Front entry door", hinge="start")
    # West wall (a=(-3.3,-12.4) -> b=(-3.3,12.0)); `at` is world z.
    p.window(w, -10.0, 1.2, 1.2, 0.85, "Primary bedroom west window")
    p.window(w, -3.85, 1.0, 0.9, 1.4, "Office high window")
    p.window(w, -0.8, 1.2, 0.8, 1.9, "Kitchen high window")
    p.window(w, 6.0, 1.2, 0.8, 1.9, "Garage high window")
    # East wall (a=(3.3,-12.4) -> b=(3.3,12.0)).
    p.window(e, -10.0, 1.2, 1.2, 0.85, "Bedroom 2 east window")
    p.window(e, -4.55, 0.7, 0.6, 1.7, "Half bath high window")
    p.window(e, 0.6, 1.2, 0.8, 1.9, "Living high window")
    p.window(e, 7.5, 1.4, 1.2, 0.85, "Living front window")

    # --- Interior openings.
    p.door(w_core_n, -1.95, 0.9, 2.1, label="Office door")
    p.gap(w_core_n, 0.0, 1.0, 2.2, label="Bedroom hall archway")
    p.door(w_hall_w, -10.0, 0.85, 2.1, label="Primary bedroom door")
    p.door(w_hall_w, -3.9, 0.8, 2.1, label="Office hall door")
    p.door(w_hall_e, -10.0, 0.85, 2.1, label="Bedroom 2 door")
    p.door(w_hall_e, -6.6, 0.8, 2.1, label="Hall bath door")
    p.door(w_hall_e, -4.55, 0.8, 2.1, label="Half bath door")
    p.door(w_hall_e, -3.1, 0.8, 2.1, label="Walk-in closet door")
    p.door(w_west_1, -1.95, 0.8, 2.1, label="Primary bath door")
    p.door(w_garage_e, 10.7, 0.85, 2.1, label="Garage entry door")

    # --- Rooms.
    p.room("main", "Open Kitchen & Living", (0.0, 0.0), "oak-floor")
    p.room("main", "Tandem Garage & Utility", (-1.4, 7.5), "concrete")
    p.room("main", "Hall", (0.0, -6.0), "oak-floor")
    p.room("main", "Primary Bedroom", (-1.9, -10.0), "oak-floor")
    p.room("main", "Primary Bath", (-1.9, -6.6), "bath-tile")
    p.room("main", "Home Office", (-1.9, -3.9), "oak-floor")
    p.room("main", "Bedroom 2", (1.9, -10.0), "oak-floor")
    p.room("main", "Hall Bath", (1.9, -6.6), "bath-tile")
    p.room("main", "Half Bath", (1.9, -4.55), "bath-tile")
    p.room("main", "Walk-In Closet", (1.9, -3.1), "oak-floor")

    # --- Open Kitchen & Living: kitchen in the north half of the core.
    p.put_against("main", "W", -3.3, -1.3, "kitchen-run", "Sink run & uppers", 1.5, 0.64, 0.92,
                  "oak-furniture", thickness=0.22, variant="sink")
    p.put_against("main", "W", -3.3, -0.05, "range", "Range & hood", 0.76, 0.66, 0.92,
                  "smoked-metal", thickness=0.22, variant="range")
    p.put_against("main", "W", -3.3, 1.05, "kitchen-run", "Base cabinets", 1.0, 0.64, 0.92,
                  "oak-furniture", thickness=0.22, variant="base")
    p.put_against("main", "W", -3.3, 2.35, "fridge", "Refrigerator", 0.9, 0.72, 2.15,
                  "smoked-metal", thickness=0.22)
    p.put("main", "kitchen-island", "Kitchen island", -1.35, 0.2, 90, 2.2, 0.9, 0.93,
          "oak-furniture", uid="island", variant="island")
    p.put("main", "barstool", "Island stool", -0.55, -0.55, -90, 0.44, 0.44, 1.0, "oak-furniture")
    p.put("main", "barstool", "Island stool", -0.55, 0.2, -90, 0.44, 0.44, 1.0, "oak-furniture")
    p.put("main", "barstool", "Island stool", -0.55, 0.95, -90, 0.44, 0.44, 1.0, "oak-furniture")
    p.put("main", "decor", "Fruit bowl", -1.35, 0.2, 0, 0.3, 0.3, 0.14, "ceramic",
          elevation=0.94, collision=False)
    p.put("main", "pendant", "Island pendant", -1.35, 0.2, 0, 0.36, 0.36, 0.34, "smoked-metal",
          elevation=2.0, collision=False)
    # Living strip along the front (east of the garage).
    p.put_against("main", "E", 3.3, 5.5, "sofa", "Linen sofa", 2.2, 0.95, 0.86, "linen",
                  thickness=0.22)
    p.put("main", "rug", "Natural jute rug", 1.75, 5.5, 0, 1.9, 2.8, 0.012, "rug-jute",
          elevation=0.006, collision=False)
    p.put("main", "coffee-table", "Oak coffee table", 1.6, 5.5, 90, 1.1, 0.6, 0.4,
          "oak-furniture")
    p.put_against("main", "W", 0.4, 5.5, "media-console", "Media console & wall TV", 1.8, 0.45,
                  1.5, "oak-furniture", thickness=0.12)
    p.put("main", "plant", "Fiddle-leaf fig", 2.8, 3.5, 0, 0.55, 0.55, 1.4, "terracotta")
    p.put("main", "floor-lamp", "Floor lamp", 0.75, 7.2, 0, 0.38, 0.38, 1.55, "smoked-metal")
    # Dining by the front window / entry.
    p.put("main", "dining-table", "Dining table", 1.8, 8.8, 0, 1.7, 0.85, 0.75,
          "oak-furniture")
    for cx, cz, rot in ((1.4, 8.1, 0), (2.2, 8.1, 0), (1.4, 9.5, 180), (2.2, 9.5, 180)):
        p.put("main", "dining-chair", "Dining chair", cx, cz, rot, 0.46, 0.48, 0.86,
              "oak-furniture")
    p.put("main", "pendant", "Dining pendant", 1.8, 8.8, 0, 0.42, 0.42, 0.32, "smoked-metal",
          elevation=2.0, collision=False)

    # --- Tandem Garage & Utility.
    p.put("main", "garage-door", "Tandem garage door", -1.45, 11.83, 0, 2.6, 0.08, 2.2,
          "charcoal-metal", uid="garage-door", collision=True)
    p.put_against("main", "N", 3.0, -2.5, "washer", "Front-load washer", 0.68, 0.7, 0.95,
                  "ceramic")
    p.put_against("main", "N", 3.0, -1.75, "dryer", "Front-load dryer", 0.68, 0.7, 0.95,
                  "ceramic")
    p.put_against("main", "N", 3.0, -0.7, "utility-sink", "Utility sink", 0.6, 0.6, 1.15,
                  "ceramic")
    p.put_against("main", "W", -3.3, 8.6, "workbench", "Workbench", 1.6, 0.6, 0.9,
                  "oak-furniture", thickness=0.22)
    p.put_against("main", "W", -3.3, 7.0, "tool-cabinet", "Rolling tool cabinet", 0.8, 0.45,
                  1.0, "charcoal-metal", thickness=0.22)

    # --- Primary Bedroom.
    p.put("main", "bed", "Queen bed with linen", -1.95, -11.26, 0, 1.5, 2.0, 0.55, "walnut")
    p.put_against("main", "W", -3.3, -12.0, "nightstand", "Oak nightstand", 0.4, 0.4, 0.5,
                  "oak-furniture", thickness=0.22)
    p.put_against("main", "W", -3.3, -8.9, "dresser", "Oak dresser", 0.9, 0.42, 0.8,
                  "oak-furniture", thickness=0.22)
    p.put("main", "rug", "Wool bedroom rug", -1.95, -10.0, 0, 1.8, 2.4, 0.012, "rug-jute",
          elevation=0.006, collision=False)

    # --- Primary Bath.
    p.put_against("main", "W", -3.3, -6.2, "vanity", "Vanity with basin", 0.9, 0.5, 0.86,
                  "oak-furniture", thickness=0.22)
    p.put_against("main", "E", -0.6, -6.0, "shower", "Glass shower", 1.2, 0.9, 2.1,
                  "bath-tile", thickness=0.12)
    p.put_against("main", "E", -0.6, -7.0, "toilet", "Toilet", 0.42, 0.68, 0.78, "ceramic",
                  thickness=0.12)

    # --- Home Office.
    p.put_against("main", "W", -3.3, -4.2, "dining-table", "Writing desk", 1.4, 0.6, 0.75,
                  "walnut", thickness=0.22)
    p.put("main", "dining-chair", "Desk chair", -2.05, -4.2, -90, 0.46, 0.48, 0.86, "walnut")
    p.put_against("main", "N", -5.3, -1.35, "closet-shelving", "Built-in bookcase", 1.2, 0.45,
                  2.0, "walnut", thickness=0.12)
    p.put("main", "decor", "Desk lamp & tray", -2.95, -4.2, 0, 0.28, 0.28, 0.34, "brass",
          elevation=0.765, collision=False)

    # --- Bedroom 2.
    p.put("main", "bed", "Queen bed with linen", 1.95, -11.26, 0, 1.5, 2.0, 0.55, "walnut")
    p.put_against("main", "E", 3.3, -12.0, "nightstand", "Oak nightstand", 0.4, 0.4, 0.5,
                  "oak-furniture", thickness=0.22)
    p.put_against("main", "E", 3.3, -8.9, "dresser", "Oak dresser", 0.9, 0.42, 0.8,
                  "oak-furniture", thickness=0.22)
    p.put("main", "rug", "Wool bedroom rug", 1.95, -10.0, 0, 1.8, 2.4, 0.012, "rug-jute",
          elevation=0.006, collision=False)

    # --- Hall Bath (full).
    p.put_against("main", "N", -7.8, 1.5, "bathtub", "Cast-iron tub", 1.65, 0.72, 0.58,
                  "ceramic", thickness=0.12)
    p.put_against("main", "E", 3.3, -6.0, "vanity", "Vanity with basin", 1.0, 0.5, 0.86,
                  "oak-furniture", thickness=0.22)
    p.put_against("main", "S", -5.3, 1.35, "toilet", "Toilet", 0.42, 0.68, 0.78, "ceramic",
                  thickness=0.12)

    # --- Half Bath.
    p.put_against("main", "N", -5.3, 2.55, "vanity", "Powder vanity", 0.7, 0.4, 0.86,
                  "oak-furniture", thickness=0.12)
    p.put_against("main", "S", -3.8, 2.35, "toilet", "Toilet", 0.42, 0.68, 0.78, "ceramic",
                  thickness=0.12)

    # --- Walk-In Closet.
    p.put_against("main", "N", -3.8, 2.0, "closet-shelving", "Closet shelving", 1.8, 0.5, 2.1,
                  "oak-furniture", thickness=0.12)

    # --- Front entry stoop and rear courtyard deck.
    p.deck("main", "Front stoop", [(0.9, 12.0), (2.8, 12.0), (2.8, 13.5), (0.9, 13.5)],
           elevation=0.26, thickness=0.14, material="concrete",
           steps={"x": 1.85, "z": 13.5, "width": 1.4, "count": 2, "depth": 0.32})
    p.deck("main", "Rear courtyard", [(-2.6, -15.6), (2.6, -15.6), (2.6, -12.4),
                                     (-2.6, -12.4)],
           elevation=0.26, thickness=0.14, material="deck-wood",
           railings=[((-2.6, -15.6), (-2.6, -12.4)), ((2.6, -12.4), (2.6, -15.6)),
                     ((-2.6, -15.6), (2.6, -15.6))])
    p.put("main", "patio-dining", "Courtyard bistro set", 0.0, -14.0, 0, 2.0, 1.6, 0.76,
          "oak-furniture", collision=False)
    p.put("main", "firepit", "Stone firepit", 1.75, -14.7, 0, 1.1, 1.1, 0.38, "rock")

    # --- Roof: gable with ridge along the depth (gable ends front and back).
    p.gable("main", "roof-main", (-3.3, -12.4, 3.3, 12.0), lv["elev"], wall_height=H,
            ridge_axis="z", pitch=0.5, overhang=0.45, gable_overhang=0.35)

    # --- Cameras.
    p.camera("cam-plan", "Live model", (-15.0, 16.0, 19.0), (0.0, 1.5, 0.0), 34.0, "orbit",
             "daylight", ["plan"], "Drawing-board companion view.")
    p.camera("cam-approach", "Approach", (6.5, 3.2, 19.0), (0.2, 1.8, 8.0), 40.0, "orbit",
             "golden", ["walkthrough", "comparison"], "Stoop, front door and garage bay.")
    p.camera("cam-kitchen", "Kitchen", (0.3, 1.92, -1.6), (-2.0, 1.2, 0.4), 62.0, "walk",
             "golden", ["walkthrough", "comparison"], "Galley kitchen and island.")
    p.camera("cam-living", "Living Room", (1.8, 1.92, 7.5), (2.4, 1.3, 5.2), 64.0, "walk",
             "golden", ["walkthrough", "comparison"], "Living strip and dining nook.")
    p.camera("cam-deck", "Deck", (-5.0, 3.0, -20.0), (0.0, 1.6, -13.0), 46.0, "orbit",
             "golden", ["walkthrough", "comparison", "reveal"], "Rear courtyard deck.")
    p.camera("cam-cutaway", "Cutaway", (-5.0, 3.0, -20.0), (0.0, 1.6, -13.0), 46.0, "orbit",
             "golden", ["build", "reveal", "comparison"], "Fixed view for the section sweep.")
    p.camera("cam-build", "Build overview", (-10.5, 11.0, 17.0), (0.0, 1.5, 0.0), 42.0, "orbit",
             "golden", ["build", "comparison"], "Three-quarter build overview.")

    p.site(radius=46.0, clearing=17.0, trees=2, seed=67, path=((1.85, 13.6), (1.85, 15.0), 1.4))
    path = p.write(ROOT)
    print("wrote", path)


if __name__ == "__main__":
    main()
