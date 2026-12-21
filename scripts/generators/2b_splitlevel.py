#!/usr/bin/env python3
"""Split-Level with Attached 2-Car Garage template generator (Wave 2B).

Native two-level split-level: the main slab (garage, rec room, utility, living, dining, kitchen,
half bath, pantry, stair hall) at 300 mm and the elevated bedroom wing (3 bedrooms, 2 baths,
hall) at 1500 mm, linked by a straight 7-riser stair and a raised rear deck at the upper floor.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from importlib import import_module
lib = import_module("2b_lib")
Project = lib.Project

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))


def main():
    p = Project(
        "split-level-garage",
        "Split-Level with Attached Garage",
        "3 bedrooms · 2.5 baths · two levels",
        "A staggered split-level with an attached two-car garage, rec room and laundry on the "
        "main slab, a central living, dining and island kitchen wing, and an elevated bedroom "
        "wing reached by a short flight of stairs, with a raised rear deck.",
        "Split-Level", "craftsman_warm", "suburban_lawn", "103 × 26 ft",
    )
    main_lv = p.level("main", "Main floor", 300, 2700)
    upper_lv = p.level("upper", "Bedroom wing", 1500, 2700)
    H = 3.0

    # ======================= MAIN LEVEL =======================
    m = p.ext_rect("main", -15.0, -4.0, 5.0, 4.0, height=H, ext="cedar", inn="plaster",
                   prefix="Main ")
    mn, me, ms, mw = m["n"], m["e"], m["s"], m["w"]
    # Interior walls, main level.
    w_gar_e = p.wall("main", (-8.6, -4.0), (-8.6, 4.0), 0.12, "interior", "plaster", "plaster",
                     H, "Garage east wall")
    w_liv_w = p.wall("main", (-5.0, -4.0), (-5.0, 4.0), 0.12, "interior", "plaster", "plaster",
                     H, "Living wing west wall")
    w_rec_u = p.wall("main", (-8.6, 0.2), (-5.0, 0.2), 0.12, "interior", "plaster", "plaster",
                     H, "Rec / utility wall")
    w_liv_w2 = p.wall("main", (-5.0, 1.4), (0.6, 1.4), 0.12, "interior", "plaster", "plaster",
                      H, "Living / dining wall")
    w_core = p.wall("main", (0.6, -4.0), (0.6, 4.0), 0.12, "interior", "plaster", "plaster",
                    H, "Living wing east wall")
    w_kit_n = p.wall("main", (0.6, 0.0), (5.0, 0.0), 0.12, "interior", "plaster", "plaster",
                     H, "Kitchen north wall")
    w_stair_w = p.wall("main", (2.4, -4.0), (2.4, 0.0), 0.12, "interior", "plaster", "plaster",
                       H, "Stair hall west wall")
    w_hb_p = p.wall("main", (0.6, -2.0), (2.4, -2.0), 0.12, "interior", "plaster", "plaster",
                    H, "Half bath / pantry wall")

    # Main exterior openings.
    # South wall a=(-15,4) -> b=(5,4).
    p.gap(ms, -11.8, 4.8, 2.4, label="Garage door opening")
    p.door(ms, -4.2, 1.0, 2.1, label="Front entry door", hinge="start")
    p.window(ms, 2.2, 1.2, 1.1, 1.05, "Kitchen south window")
    # North wall a=(-15,-4) -> b=(5,-4).
    p.window(mn, -12.0, 1.2, 0.9, 1.5, "Garage north window")
    p.window(mn, -1.2, 1.6, 1.2, 0.85, "Living room north window")
    # West wall a=(-15,-4) -> b=(-15,4): `at` is z.
    p.window(mw, 0.5, 1.3, 0.9, 1.5, "Garage west high window")
    # East wall a=(5,-4) -> b=(5,4): `at` is z.
    p.gap(me, -3.3, 1.1, 2.2, label="Stair opening to bedroom wing")
    p.window(me, 2.8, 1.0, 0.8, 1.6, "Kitchen east high window")
    # Interior doors main.
    p.door(w_gar_e, -2.4, 0.9, 2.1, label="Garage to rec room door")
    p.door(w_liv_w, -3.2, 0.9, 2.1, label="Rec room to living door")
    p.door(w_liv_w, 2.8, 0.9, 2.1, label="Utility to dining door")
    p.door(w_rec_u, -6.5, 0.8, 2.1, label="Rec to utility door")
    p.gap(w_liv_w2, -2.2, 1.8, 2.3, label="Living / dining opening")
    p.door(w_core, -3.0, 0.8, 2.1, label="Half bath door")
    p.gap(w_core, 2.8, 1.2, 2.3, label="Dining to kitchen archway")
    p.door(w_kit_n, 1.5, 0.8, 2.1, label="Pantry door")
    p.door(w_kit_n, 3.7, 0.9, 2.1, label="Stair hall door")

    # Main rooms.
    p.room("main", "Living Room", (-1.9, -0.4), "oak-floor")
    p.room("main", "Dining Room", (-2.3, 2.6), "oak-floor")
    p.room("main", "Kitchen", (2.2, 1.9), "oak-floor")
    p.room("main", "Stair Hall", (3.6, -1.6), "oak-floor")
    p.room("main", "Half Bath", (1.3, -3.0), "bath-tile")
    p.room("main", "Pantry", (1.4, -1.0), "oak-floor")
    p.room("main", "Garage", (-11.8, 0.0), "concrete")
    p.room("main", "Rec Room", (-6.8, -1.9), "oak-floor")
    p.room("main", "Utility & Laundry", (-6.8, 2.0), "concrete")

    # Main furniture: Living Room.
    p.put_against("main", "N", -4.0, -3.4, "fireplace", "Stone fireplace & mantel", 1.7, 0.5,
                  1.7, "concrete", thickness=0.22)
    p.put("main", "sofa", "Oatmeal linen sofa", -1.9, -1.0, 180, 2.3, 0.95, 0.86, "linen")
    p.put("main", "coffee-table", "Oak coffee table", -1.9, -2.5, 0, 1.1, 0.6, 0.4,
          "oak-furniture")
    p.put("main", "rug", "Living room rug", -1.9, -1.8, 0, 3.2, 2.6, 0.012, "rug-jute",
          elevation=0.006, collision=False)
    p.put("main", "armchair", "Forest armchair", -4.0, -1.6, 90, 0.82, 0.84, 0.84, "linen-green")
    p.put("main", "floor-lamp", "Floor lamp", -4.5, 0.8, 0, 0.38, 0.38, 1.55, "smoked-metal")
    p.put("main", "plant", "Fiddle-leaf fig", -0.1, 1.0, 0, 0.55, 0.55, 1.4, "terracotta")
    p.put("main", "decor", "Mantel clock & bowl", -3.4, -3.5, 0, 0.4, 0.25, 0.28, "brass",
          elevation=1.0, collision=False)

    # Dining Room.
    p.put("main", "dining-table", "Oak dining table", -2.3, 2.65, 0, 1.7, 0.9, 0.75,
          "oak-furniture")
    for cx, cz, rot in ((-2.7, 2.0, 0), (-1.9, 2.0, 0), (-2.7, 3.3, 180), (-1.9, 3.3, 180)):
        p.put("main", "dining-chair", "Dining chair", cx, cz, rot, 0.46, 0.48, 0.86,
              "oak-furniture")
    p.put("main", "pendant", "Dining pendant", -2.3, 2.65, 0, 0.42, 0.42, 0.32, "smoked-metal",
          elevation=2.0, collision=False)
    p.put("main", "rug", "Dining rug", -2.3, 2.65, 0, 2.6, 1.8, 0.012, "rug-jute",
          elevation=0.006, collision=False)

    # Kitchen.
    p.put_against("main", "S", 4.0, 1.7, "kitchen-run", "Sink run & uppers", 1.5, 0.64, 0.92,
                  "oak-furniture", thickness=0.22, variant="sink")
    p.put_against("main", "S", 4.0, 3.0, "range", "Range & hood", 0.76, 0.66, 0.92,
                  "smoked-metal", thickness=0.22, variant="range")
    p.put_against("main", "S", 4.0, 4.1, "kitchen-run", "Base cabinets", 0.9, 0.64, 0.92,
                  "oak-furniture", thickness=0.22, variant="base")
    p.put_against("main", "E", 5.0, 0.95, "fridge", "Refrigerator", 0.9, 0.72, 2.15,
                  "smoked-metal", thickness=0.22)
    p.put("main", "kitchen-island", "Kitchen island", 2.2, 2.15, 180, 2.0, 0.9, 0.93,
          "oak-furniture", uid="island", variant="island")
    p.put("main", "barstool", "Island stool", 1.7, 1.43, 0, 0.44, 0.44, 1.0, "oak-furniture")
    p.put("main", "barstool", "Island stool", 2.7, 1.43, 0, 0.44, 0.44, 1.0, "oak-furniture")
    p.put("main", "pendant", "Island pendant", 2.2, 2.15, 0, 0.36, 0.36, 0.34, "smoked-metal",
          elevation=2.0, collision=False)
    p.put("main", "decor", "Fruit bowl", 2.2, 2.15, 0, 0.3, 0.3, 0.14, "ceramic",
          elevation=0.94, collision=False)

    # Stair Hall.
    p.put("main", "plant", "Hall plant", 2.8, -1.0, 0, 0.5, 0.5, 1.3, "terracotta")

    # Half Bath.
    p.put_against("main", "N", -4.0, 1.55, "vanity", "Powder vanity", 0.7, 0.4, 0.86,
                  "oak-furniture", thickness=0.22)
    p.put_against("main", "S", -2.0, 1.5, "toilet", "Toilet", 0.42, 0.68, 0.78, "ceramic")

    # Pantry.
    p.put_against("main", "W", 0.6, -1.0, "closet-shelving", "Pantry shelving", 1.5, 0.45, 2.0,
                  "oak-furniture")

    # Garage.
    p.put("main", "garage-door", "Sectional garage door", -11.8, 3.83, 0, 4.8, 0.08, 2.4,
          "plaster", uid="garage-door", collision=True)
    p.put_against("main", "W", -15.0, -2.6, "workbench", "Heavy workbench", 1.9, 0.65, 0.9,
                  "oak-furniture", thickness=0.22)
    p.put_against("main", "W", -15.0, 0.6, "workbench", "Heavy workbench", 1.9, 0.65, 0.9,
                  "oak-furniture", thickness=0.22)
    p.put_against("main", "W", -15.0, 2.5, "tool-cabinet", "Rolling tool cabinet", 0.9, 0.5,
                  1.0, "charcoal-metal", thickness=0.22)
    p.put_against("main", "N", -4.0, -9.3, "utility-sink", "Garage utility sink", 0.6, 0.6,
                  1.15, "ceramic", thickness=0.22)

    # Rec Room.
    p.put_against("main", "E", -5.0, -0.9, "sofa", "Rec room sofa", 1.9, 0.9, 0.86, "linen-green")
    p.put("main", "rug", "Rec room rug", -7.0, -0.9, 0, 2.2, 1.8, 0.012, "rug-jute",
          elevation=0.006, collision=False)
    p.put_against("main", "W", -8.6, -0.9, "media-console", "Media console & wall TV", 1.4, 0.45,
                  1.45, "oak-furniture", thickness=0.12)
    p.put("main", "coffee-table", "Rec room coffee table", -7.1, -0.9, 0, 0.9, 0.5, 0.4,
          "oak-furniture")

    # Utility & Laundry.
    p.put_against("main", "W", -8.6, 0.95, "washer", "Front-load washer", 0.68, 0.7, 0.95,
                  "ceramic")
    p.put_against("main", "W", -8.6, 1.7, "dryer", "Front-load dryer", 0.68, 0.7, 0.95,
                  "ceramic")
    p.put_against("main", "W", -8.6, 2.8, "utility-sink", "Utility sink", 0.6, 0.6, 1.15,
                  "ceramic")
    p.put_against("main", "S", 4.0, -7.3, "workbench", "Folding workbench", 1.8, 0.65, 0.9,
                  "oak-furniture", thickness=0.22)

    # Stair main -> upper: 7 risers (1.2 m), 6 treads, straight east.
    p.stair("main", "stair-upper", (3.25, -3.3), 0.0, 1.2, 7, 6, 1.6, width=1.0,
            direction="up", name="Stair to bedroom wing")

    # Main front stoop.
    p.deck("main", "Front stoop", [(-5.3, 4.0), (-3.1, 4.0), (-3.1, 5.4), (-5.3, 5.4)],
           elevation=0.26, thickness=0.14, material="concrete",
           steps={"x": -4.2, "z": 5.4, "width": 1.4, "count": 2, "depth": 0.32})

    # ======================= UPPER LEVEL (bedroom wing) =======================
    u = p.ext_rect("upper", 5.0, -4.0, 16.4, 2.4, height=H, ext="cedar", inn="plaster",
                   prefix="Wing ")
    un, ue, us, uw = u["n"], u["e"], u["s"], u["w"]
    w_hall_n = p.wall("upper", (5.0, -2.7), (16.4, -2.7), 0.12, "interior", "plaster",
                      "plaster", H, "Bedroom hall south wall")
    w_pb = p.wall("upper", (8.0, -2.7), (8.0, 2.4), 0.12, "interior", "plaster", "plaster",
                  H, "Primary bedroom / bath wall")
    w_hb = p.wall("upper", (9.8, -2.7), (9.8, 2.4), 0.12, "interior", "plaster", "plaster",
                  H, "Primary bath / hall bath wall")
    w_b2 = p.wall("upper", (11.6, -2.7), (11.6, 2.4), 0.12, "interior", "plaster", "plaster",
                  H, "Hall bath / bedroom 2 wall")
    w_b3 = p.wall("upper", (14.0, -2.7), (14.0, 2.4), 0.12, "interior", "plaster", "plaster",
                  H, "Bedroom 2 / bedroom 3 wall")

    # Upper exterior openings.
    # West wall a=(5,-4) -> b=(5,2.4): stair opening.
    p.gap(uw, -3.3, 1.1, 2.2, label="Stair opening from main stair hall")
    # North wall a=(5,-4) -> b=(16.4,-4): hall windows.
    p.window(un, 8.6, 1.2, 1.2, 0.85, "Bedroom hall north window A")
    p.window(un, 12.8, 1.2, 1.2, 0.85, "Bedroom hall north window B")
    # East wall a=(16.4,-4) -> b=(16.4,2.4): bedroom 3 east window.
    p.window(ue, -0.3, 1.2, 1.2, 0.85, "Bedroom 3 east window")
    # South wall a=(5,2.4) -> b=(16.4,2.4).
    p.window(us, 6.5, 1.4, 1.2, 0.8, "Primary bedroom south window")
    p.window(us, 8.9, 0.7, 0.9, 1.3, "Primary bath south window")
    p.window(us, 10.4, 0.7, 0.9, 1.3, "Hall bath south window")
    p.window(us, 12.8, 1.4, 1.2, 0.8, "Bedroom 2 south window")
    p.window(us, 15.1, 1.1, 1.2, 0.8, "Bedroom 3 south window")
    # Upper interior doors.
    p.door(w_hall_n, 6.5, 0.85, 2.1, label="Primary bedroom door")
    p.door(w_hall_n, 10.6, 0.8, 2.1, label="Hall bath door")
    p.door(w_hall_n, 12.7, 0.85, 2.1, label="Bedroom 2 door")
    p.door(w_hall_n, 15.2, 0.85, 2.1, label="Bedroom 3 door")
    p.door(w_pb, 0.2, 0.8, 2.1, label="Primary bath door")

    p.room("upper", "Hall", (10.5, -3.3), "oak-floor")
    p.room("upper", "Primary Bedroom", (6.5, -0.4), "oak-floor")
    p.room("upper", "Primary Bath", (8.9, -0.2), "bath-tile")
    p.room("upper", "Hall Bath", (10.7, -0.2), "bath-tile")
    p.room("upper", "Bedroom 2", (12.8, -0.6), "oak-floor")
    p.room("upper", "Bedroom 3", (15.1, -0.6), "oak-floor")

    # Bedroom Hall runner.
    p.put("upper", "rug", "Hall runner", 10.5, -3.3, 0, 5.0, 0.8, 0.012, "rug-jute",
          elevation=0.006, collision=False)

    # Primary Bedroom (south half).
    p.put("upper", "king-bed", "King bed with linen", 6.5, 1.235, 180, 1.85, 2.05, 0.55,
          "walnut")
    p.put_against("upper", "S", 2.4, 5.31, "nightstand", "Oak nightstand", 0.36, 0.38, 0.5,
                  "oak-furniture", thickness=0.22)
    p.put_against("upper", "S", 2.4, 7.7, "nightstand", "Oak nightstand", 0.36, 0.38, 0.5,
                  "oak-furniture", thickness=0.22)
    p.put_against("upper", "E", 8.0, -1.2, "dresser", "Oak dresser", 0.9, 0.42, 0.8,
                  "oak-furniture")
    p.put_against("upper", "W", 5.0, -1.8, "wardrobe", "Oak wardrobe", 1.1, 0.58, 2.1,
                  "oak-furniture", thickness=0.22)
    p.put("upper", "rug", "Primary bedroom rug", 6.5, 0.4, 0, 2.2, 2.4, 0.012, "rug-jute",
          elevation=0.006, collision=False)

    # Primary Bath.
    p.put_against("upper", "S", 2.4, 8.9, "double-vanity", "Double-sink vanity", 1.6, 0.55, 0.9,
                  "oak-furniture", thickness=0.22)
    p.put_against("upper", "N", -2.7, 8.9, "shower", "Glass shower", 1.2, 0.9, 2.1,
                  "bath-tile")
    p.put_against("upper", "E", 9.8, -0.9, "toilet", "Toilet", 0.42, 0.68, 0.78, "ceramic")

    # Hall Bath.
    p.put_against("upper", "S", 2.4, 10.7, "bathtub", "Cast-iron tub", 1.6, 0.72, 0.58,
                  "ceramic", thickness=0.22)
    p.put_against("upper", "W", 9.8, -1.3, "vanity", "Vanity with basin", 0.9, 0.5, 0.86,
                  "oak-furniture")
    p.put_against("upper", "E", 11.6, -0.9, "toilet", "Toilet", 0.42, 0.68, 0.78, "ceramic")

    # Bedroom 2.
    p.put("upper", "twin-bed", "Twin bed with linen", 12.69, 0.6, 90, 1.0, 2.0, 0.55, "walnut")
    p.put_against("upper", "N", -2.7, 11.95, "nightstand", "Oak nightstand", 0.36, 0.38, 0.5,
                  "oak-furniture")
    p.put_against("upper", "E", 14.0, -1.6, "dresser", "Oak dresser", 0.9, 0.42, 0.8,
                  "oak-furniture")
    p.put("upper", "rug", "Bedroom 2 rug", 12.8, 0.8, 0, 1.5, 2.0, 0.012, "rug-jute",
          elevation=0.006, collision=False)

    # Bedroom 3.
    p.put("upper", "twin-bed", "Twin bed with linen", 15.26, 0.9, -90, 1.0, 2.0, 0.55, "walnut")
    p.put_against("upper", "W", 14.0, -1.4, "dresser", "Oak dresser", 0.9, 0.42, 0.8,
                  "oak-furniture")
    p.put("upper", "rug", "Bedroom 3 rug", 15.1, 0.8, 0, 1.4, 1.9, 0.012, "rug-jute",
          elevation=0.006, collision=False)

    # Raised rear deck off the bedroom wing.
    p.deck("upper", "Rear deck", [(5.6, 2.4), (15.8, 2.4), (15.8, 5.4), (5.6, 5.4)],
           elevation=1.5, thickness=0.14, material="deck-wood",
           railings=[((5.6, 2.4), (5.6, 5.4)), ((15.8, 2.4), (15.8, 5.4)),
                     ((5.6, 5.4), (9.5, 5.4)), ((11.5, 5.4), (15.8, 5.4))],
           steps={"x": 10.5, "z": 5.4, "width": 2.0, "count": 5, "depth": 0.32})
    p.put("upper", "patio-dining", "Deck dining set", 10.5, 3.6, 0, 2.0, 1.6, 0.76,
          "oak-furniture", collision=False)
    p.put("upper", "firepit", "Deck firepit", 7.2, 4.6, 0, 1.1, 1.1, 0.38, "rock")
    p.put("upper", "deck-chair", "Deck chair", 12.8, 4.5, 180, 0.6, 0.62, 0.82, "linen-green")
    p.put("upper", "deck-chair", "Deck chair", 13.6, 3.5, 180, 0.6, 0.62, 0.82, "linen-green")

    # ======================= ROOFS =======================
    p.gable("main", "roof-main", (-15.0, -4.0, 5.0, 4.0), main_lv["elev"], wall_height=H,
            ridge_axis="x", pitch=0.42, overhang=0.55, gable_overhang=0.4)
    p.gable("upper", "roof-upper", (5.0, -4.0, 16.4, 2.4), upper_lv["elev"], wall_height=H,
            ridge_axis="x", pitch=0.42, overhang=0.55, gable_overhang=0.4)

    # ======================= CAMERAS =======================
    p.camera("cam-plan", "Live model", (-20.0, 19.5, 24.0), (-1.0, 2.0, 0.0), 34.0, "orbit",
             "daylight", ["plan"], "Drawing-board companion view.")
    p.camera("cam-approach", "Approach", (-18.0, 5.5, 18.0), (-4.0, 2.4, 0.0), 40.0, "orbit",
             "golden", ["walkthrough", "comparison"], "Front facade, garage and stoop.")
    p.camera("cam-kitchen", "Kitchen", (1.05, 1.92, 1.05), (2.8, 1.3, 3.0), 62.0, "walk",
             "golden", ["walkthrough", "comparison"], "Island kitchen and sink run.")
    p.camera("cam-living", "Living Room", (0.0, 1.92, 0.1), (-2.8, 1.4, -3.0), 64.0, "walk",
             "golden", ["walkthrough", "comparison"], "Living room and fireplace.")
    p.camera("cam-deck", "Deck", (10.0, 4.5, 13.0), (9.0, 3.0, 2.5), 46.0, "orbit", "golden",
             ["walkthrough", "comparison", "reveal"], "Elevated bedroom wing and rear deck.")
    p.camera("cam-cutaway", "Cutaway", (10.0, 4.5, 13.0), (9.0, 3.0, 2.5), 46.0, "orbit",
             "golden", ["build", "reveal", "comparison"], "Fixed view for the section sweep.")
    p.camera("cam-build", "Build overview", (-19.0, 11.0, 19.0), (-2.0, 2.5, 0.0), 42.0, "orbit",
             "golden", ["build", "comparison"], "Three-quarter build overview.")

    p.site(radius=50.0, clearing=20.0, trees=38, seed=71, path=((-11.8, 4.8), (-11.3, 27.0), 3.2))
    path = p.write(ROOT)
    print("wrote", path)


if __name__ == "__main__":
    main()
