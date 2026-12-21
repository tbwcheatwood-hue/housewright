#!/usr/bin/env python3
"""Traditional Family Colonial template generator (Wave 2B)."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from importlib import import_module
lib = import_module("2b_lib")
Project = lib.Project

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))


def main():
    p = Project(
        "traditional-family-colonial",
        "Traditional Family Colonial",
        "4 bedrooms · 2.5 baths · one story",
        "A symmetrical brick colonial with a centre hall, formal dining room, study, rear family "
        "room with fireplace, eat-in island kitchen, laundry mudroom and attached two-car garage "
        "opening onto a rear patio.",
        "Colonial", "urban_brick", "suburban_lawn", "79 × 36 ft",
    )
    lv = p.level("main", "Main floor", 300, 2700)
    H = 3.0

    # --- Exterior loop (L-shaped: main house + attached garage on the west).
    # (-8,-5.5) -> (10,-5.5) -> (10,5.5) -> (-14.2,5.5) -> (-14.2,-0.8) -> (-8,-0.8) -> close
    wn = p.wall("main", (-8.0, -5.5), (10.0, -5.5), 0.22, "exterior", "cedar", "plaster", H,
                "North wall", uid="w-north")
    we = p.wall("main", (10.0, -5.5), (10.0, 5.5), 0.22, "exterior", "cedar", "plaster", H,
                "East wall", uid="w-east")
    ws = p.wall("main", (10.0, 5.5), (-14.2, 5.5), 0.22, "exterior", "cedar", "plaster", H,
                "South wall", uid="w-south")
    wgw = p.wall("main", (-14.2, 5.5), (-14.2, -0.8), 0.22, "exterior", "cedar", "plaster", H,
                 "Garage west wall", uid="w-garage-west")
    wgn = p.wall("main", (-14.2, -0.8), (-8.0, -0.8), 0.22, "exterior", "cedar", "plaster", H,
                 "Garage north wall", uid="w-garage-north")
    wmww = p.wall("main", (-8.0, -0.8), (-8.0, -5.5), 0.22, "exterior", "cedar", "plaster", H,
                  "West wall", uid="w-west")

    # --- Interior walls.
    w_garage_house = p.wall("main", (-8.0, -0.8), (-8.0, 5.5), 0.12, "interior", "plaster",
                            "plaster", H, "Garage / house partition")
    w_hall_w = p.wall("main", (-0.6, -5.5), (-0.6, 5.5), 0.12, "interior", "plaster", "plaster",
                      H, "Centre hall west wall")
    w_hall_e = p.wall("main", (0.7, -5.5), (0.7, 5.5), 0.12, "interior", "plaster", "plaster",
                      H, "Centre hall east wall")
    # West side partitions.
    w_dining = p.wall("main", (-8.0, 2.6), (-0.6, 2.6), 0.12, "interior", "plaster", "plaster",
                      H, "Dining north wall")
    w_study = p.wall("main", (-2.6, 2.6), (-2.6, 5.5), 0.12, "interior", "plaster", "plaster",
                     H, "Study west wall")
    w_kit_fam = p.wall("main", (-4.2, -5.5), (-4.2, 2.6), 0.12, "interior", "plaster", "plaster",
                       H, "Kitchen east wall")
    w_kit_mud = p.wall("main", (-8.0, -0.6), (-4.2, -0.6), 0.12, "interior", "plaster",
                       "plaster", H, "Kitchen south wall")
    w_fam_south = p.wall("main", (-4.2, 0.2), (-0.6, 0.2), 0.12, "interior", "plaster",
                         "plaster", H, "Family room south wall")
    w_pantry = p.wall("main", (-2.4, 0.2), (-2.4, 2.6), 0.12, "interior", "plaster", "plaster",
                      H, "Pantry east wall")
    # East side partitions: Back Hall walls and room dividers.
    w_bh_n = p.wall("main", (0.7, -0.6), (10.0, -0.6), 0.12, "interior", "plaster", "plaster",
                    H, "Back hall north wall")
    w_bh_s = p.wall("main", (0.7, 0.6), (10.0, 0.6), 0.12, "interior", "plaster", "plaster",
                    H, "Back hall south wall")
    w_b2_pb = p.wall("main", (4.2, -5.5), (4.2, -0.6), 0.12, "interior", "plaster", "plaster",
                     H, "Bedroom 2 / primary bath wall")
    w_pb_mbr = p.wall("main", (6.4, -5.5), (6.4, -0.6), 0.12, "interior", "plaster", "plaster",
                      H, "Primary bath / primary bedroom wall")
    w_b3_hb = p.wall("main", (4.2, 0.6), (4.2, 5.5), 0.12, "interior", "plaster", "plaster",
                     H, "Bedroom 3 / hall bath wall")
    w_hb_b4 = p.wall("main", (6.4, 0.6), (6.4, 5.5), 0.12, "interior", "plaster", "plaster",
                     H, "Hall bath / bedroom 4 wall")

    # --- Exterior openings.
    # South wall (a=(10,5.5) -> b=(-14.2,5.5)): offsets from x=10 going west.
    p.door(ws, 0.05, 1.0, 2.1, label="Front entry door", hinge="start")
    p.window(ws, -1.6, 1.2, 1.2, 0.9, "Study south window")
    p.window(ws, -4.2, 1.4, 1.25, 0.85, "Dining south window A")
    p.window(ws, -6.4, 1.4, 1.25, 0.85, "Dining south window B")
    p.window(ws, 2.45, 1.5, 1.2, 0.8, "Bedroom 3 south window")
    p.window(ws, 8.2, 1.5, 1.2, 0.8, "Bedroom 4 south window")
    p.gap(ws, -11.1, 4.8, 2.4, label="Garage door opening")
    # North wall (a=(-8,-5.5) -> b=(10,-5.5)): offsets from x=-8 going east.
    p.door(wn, 0.05, 0.95, 2.1, label="Rear patio door", hinge="end")
    p.window(wn, -6.2, 1.4, 1.15, 1.0, "Kitchen north window")
    p.window(wn, -3.3, 1.4, 1.2, 0.85, "Family room north window")
    p.window(wn, 2.45, 1.5, 1.2, 0.8, "Bedroom 2 north window")
    p.window(wn, 5.3, 0.8, 0.9, 1.3, "Primary bath north window")
    p.window(wn, 8.2, 1.5, 1.2, 0.8, "Primary bedroom north window")
    # East wall (a=(10,-5.5) -> b=(10,5.5)): offsets from z=-5.5.
    p.window(we, -3.0, 1.3, 1.2, 0.85, "Primary bedroom east window")
    p.window(we, 0.0, 0.9, 1.1, 0.9, "Back hall east window")
    p.window(we, 3.0, 1.3, 1.2, 0.85, "Bedroom 4 east window")
    # Garage west wall (a=(-14.2,5.5) -> b=(-14.2,-0.8)): offset from z=5.5.
    p.window(wgw, 1.5, 1.4, 1.1, 1.1, "Garage west window")
    # West wall (a=(-8,-0.8) -> b=(-8,-5.5)): kitchen west window, offset from z=-0.8.
    p.window(wmww, -3.0, 1.3, 1.2, 0.9, "Kitchen west window")

    # --- Interior doors.
    p.door(w_garage_house, 1.2, 0.9, 2.1, label="Garage entry door")
    p.door(w_hall_w, -2.9, 0.9, 2.1, label="Family room door")
    p.door(w_hall_w, 1.4, 0.8, 2.1, label="Half bath door")
    p.door(w_hall_w, 4.6, 0.9, 2.1, label="Dining room door")
    p.door(w_hall_w, 3.2, 0.8, 2.1, label="Study door")
    p.gap(w_hall_e, 0.0, 1.2, 2.2, label="Hall archway")
    p.door(w_kit_mud, -6.2, 0.9, 2.1, label="Mudroom to kitchen door")
    p.door(w_pantry, 1.4, 0.8, 2.1, label="Pantry door")
    p.gap(w_kit_fam, -3.0, 1.4, 2.2, label="Kitchen pass-through opening")
    p.door(w_bh_n, 2.45, 0.9, 2.1, label="Bedroom 2 door")
    p.door(w_bh_n, 8.2, 0.9, 2.1, label="Primary bedroom door")
    p.door(w_pb_mbr, -1.2, 0.8, 2.1, label="Primary bath door")
    p.door(w_bh_s, 2.45, 0.9, 2.1, label="Bedroom 3 door")
    p.door(w_bh_s, 5.3, 0.8, 2.1, label="Hall bath door")
    p.door(w_bh_s, 8.2, 0.9, 2.1, label="Bedroom 4 door")

    # --- Rooms.
    p.room("main", "Centre Hall", (0.05, 1.0), "oak-floor")
    p.room("main", "Back Hall", (5.0, 0.0), "oak-floor")
    p.room("main", "Formal Dining", (-5.3, 4.0), "oak-floor")
    p.room("main", "Study", (-1.6, 4.0), "oak-floor")
    p.room("main", "Kitchen", (-6.2, -3.0), "oak-floor")
    p.room("main", "Family Room", (-2.4, -2.6), "oak-floor")
    p.room("main", "Mudroom & Laundry", (-6.0, 1.0), "concrete")
    p.room("main", "Pantry", (-3.3, 1.4), "oak-floor")
    p.room("main", "Half Bath", (-1.5, 1.6), "bath-tile")
    p.room("main", "Garage", (-11.0, 2.3), "concrete")
    p.room("main", "Bedroom 2", (2.45, -3.0), "oak-floor")
    p.room("main", "Primary Bath", (5.3, -3.0), "bath-tile")
    p.room("main", "Primary Bedroom", (8.2, -3.0), "oak-floor")
    p.room("main", "Bedroom 3", (2.45, 3.0), "oak-floor")
    p.room("main", "Hall Bath", (5.3, 3.0), "bath-tile")
    p.room("main", "Bedroom 4", (8.2, 3.0), "oak-floor")

    # --- Furniture: Formal Dining.
    p.put("main", "dining-table", "Formal walnut dining table", -5.3, 4.05, 0, 1.9, 0.95, 0.75,
          "walnut")
    for cx, cz, rot in ((-5.75, 3.4, 0), (-4.85, 3.4, 0), (-5.75, 4.7, 180), (-4.85, 4.7, 180),
                        (-6.65, 4.05, 90), (-3.95, 4.05, -90)):
        p.put("main", "dining-chair", "Formal dining chair", cx, cz, rot, 0.46, 0.48, 0.86,
              "walnut")
    p.put("main", "pendant", "Dining chandelier", -5.3, 4.05, 0, 0.46, 0.46, 0.36, "smoked-metal",
          elevation=2.0, collision=False)
    p.put("main", "rug", "Formal dining rug", -5.3, 4.05, 0, 3.0, 2.0, 0.012, "rug-jute",
          elevation=0.006, collision=False)

    # --- Study.
    p.put("main", "dining-table", "Writing desk", -1.6, 5.0, 0, 1.4, 0.6, 0.75, "walnut")
    p.put("main", "dining-chair", "Desk chair", -1.6, 4.35, 180, 0.46, 0.48, 0.86, "walnut")
    p.put_against("main", "N", 2.6, -1.6, "closet-shelving", "Built-in bookcase", 1.6, 0.45,
                  2.0, "walnut")
    p.put("main", "decor", "Desk lamp & tray", -1.15, 5.05, 0, 0.3, 0.3, 0.36, "brass",
          elevation=0.765, collision=False)

    # --- Kitchen (eat-in with island seating).
    p.put_against("main", "N", -5.5, -7.1, "kitchen-run", "Sink run & uppers", 1.2, 0.64, 0.92,
                  "oak-furniture", thickness=0.22, variant="sink")
    p.put_against("main", "N", -5.5, -5.85, "range", "Range & hood", 0.76, 0.66, 0.92,
                  "smoked-metal", thickness=0.22, variant="range")
    p.put_against("main", "N", -5.5, -4.75, "fridge", "Refrigerator", 0.9, 0.72, 2.15,
                  "smoked-metal", thickness=0.22)
    p.put("main", "kitchen-island", "Kitchen island", -6.3, -3.2, 90, 1.8, 0.9, 0.93,
          "oak-furniture", uid="island", variant="island")
    p.put("main", "barstool", "Island stool", -5.45, -3.75, 90, 0.44, 0.44, 1.0, "oak-furniture")
    p.put("main", "barstool", "Island stool", -5.45, -2.65, 90, 0.44, 0.44, 1.0, "oak-furniture")
    p.put("main", "pendant", "Island pendant", -6.3, -3.2, 0, 0.36, 0.36, 0.34, "smoked-metal",
          elevation=1.98, collision=False)

    # --- Family Room.
    p.put_against("main", "N", -5.5, -1.55, "fireplace", "Brick fireplace & mantel", 1.7, 0.5,
                  1.7, "concrete", thickness=0.22)
    p.put("main", "sectional-sofa", "Sectional sofa", -2.6, -1.2, 180, 2.6, 2.0, 0.86, "linen")
    p.put("main", "coffee-table", "Coffee table", -2.4, -3.5, 0, 1.1, 0.6, 0.4, "oak-furniture")
    p.put("main", "rug", "Family room rug", -2.6, -3.3, 0, 2.9, 2.2, 0.012, "rug-jute",
          elevation=0.006, collision=False)
    p.put("main", "armchair", "Armchair", -3.6, -4.2, 0, 0.82, 0.84, 0.84, "linen-green")
    p.put("main", "floor-lamp", "Floor lamp", -3.85, -4.95, 0, 0.38, 0.38, 1.55, "smoked-metal")
    p.put("main", "decor", "Mantel clock & bowl", -1.55, -4.85, 0, 0.4, 0.2, 0.28, "brass",
          elevation=0.765, collision=False)

    # --- Mudroom & Laundry.
    p.put_against("main", "S", 2.6, -6.3, "washer", "Front-load washer", 0.68, 0.7, 0.95,
                  "ceramic")
    p.put_against("main", "S", 2.6, -5.55, "dryer", "Front-load dryer", 0.68, 0.7, 0.95,
                  "ceramic")
    p.put_against("main", "S", 2.6, -4.75, "utility-sink", "Utility sink", 0.6, 0.6, 1.15,
                  "ceramic")
    p.put_against("main", "N", -0.6, -7.2, "dining-bench", "Mudroom bench", 1.4, 0.36, 0.46,
                  "oak-furniture")

    # --- Pantry & Half Bath.
    p.put_against("main", "E", -2.4, 1.4, "closet-shelving", "Pantry shelving", 1.6, 0.5, 2.1,
                  "oak-furniture")
    p.put_against("main", "N", 0.2, -1.35, "vanity", "Powder vanity", 0.7, 0.45, 0.86,
                  "oak-furniture")
    p.put_against("main", "S", 2.6, -1.2, "toilet", "Toilet", 0.42, 0.68, 0.78, "ceramic")

    # --- Garage.
    p.put("main", "garage-door", "Sectional garage door", -11.1, 5.33, 0, 4.8, 0.08, 2.4,
          "plaster", uid="garage-door", collision=True)
    p.put_against("main", "W", -14.2, 0.7, "workbench", "Workbench", 1.8, 0.65, 0.9,
                  "oak-furniture", thickness=0.22)
    p.put_against("main", "W", -14.2, 2.8, "tool-cabinet", "Rolling tool cabinet", 0.9, 0.5,
                  1.0, "charcoal-metal", thickness=0.22)
    p.put_against("main", "N", -0.8, -9.0, "utility-sink", "Garage utility sink", 0.6, 0.6, 1.15,
                  "ceramic", thickness=0.22)
    p.put_against("main", "E", -8.0, 4.0, "workbench", "Workbench", 1.8, 0.65, 0.9,
                  "oak-furniture", thickness=0.12)

    # --- Bedroom 2.
    p.put("main", "bed", "Queen bed with linen", 1.815, -4.0, 90, 1.65, 2.05, 0.55, "walnut")
    p.put_against("main", "W", 0.7, -2.75, "nightstand", "Oak nightstand", 0.46, 0.4, 0.5,
                  "oak-furniture")
    p.put_against("main", "E", 4.2, -2.5, "dresser", "Oak dresser", 0.9, 0.42, 0.8,
                  "oak-furniture")
    p.put("main", "rug", "Bedroom rug", 2.1, -2.3, 0, 2.4, 1.6, 0.012, "rug-jute",
          elevation=0.006, collision=False)

    # --- Primary Bath.
    p.put_against("main", "N", -5.5, 5.3, "double-vanity", "Double-sink vanity", 1.8, 0.55, 0.9,
                  "oak-furniture")
    p.put_against("main", "W", 4.2, -3.0, "shower", "Glass shower", 1.2, 0.9, 2.1, "bath-tile")
    p.put_against("main", "E", 6.4, -3.4, "toilet", "Toilet", 0.42, 0.68, 0.78, "ceramic")
    p.put_against("main", "S", -0.6, 5.3, "freestanding-tub", "Freestanding tub", 1.7, 0.8, 0.6,
                  "ceramic")

    # --- Primary Bedroom.
    p.put_against("main", "N", -5.5, 8.2, "king-bed", "King bed with linen", 1.93, 2.05, 0.55,
                  "walnut", thickness=0.22)
    p.put_against("main", "N", -5.5, 6.8, "nightstand", "Oak nightstand", 0.46, 0.4, 0.5,
                  "oak-furniture", thickness=0.22)
    p.put_against("main", "N", -5.5, 9.6, "nightstand", "Oak nightstand", 0.46, 0.4, 0.5,
                  "oak-furniture", thickness=0.22)
    p.put_against("main", "E", 10.0, -2.2, "dresser", "Oak dresser", 0.9, 0.42, 0.8,
                  "oak-furniture")
    p.put("main", "rug", "Wool bedroom rug", 8.2, -3.9, 0, 2.8, 2.0, 0.012, "rug-jute",
          elevation=0.006, collision=False)

    # --- Bedroom 3.
    p.put("main", "bed", "Queen bed with linen", 2.45, 4.335, 180, 1.65, 2.05, 0.55, "walnut")
    p.put_against("main", "S", 5.5, 1.05, "nightstand", "Oak nightstand", 0.46, 0.4, 0.5,
                  "oak-furniture", thickness=0.22)
    p.put_against("main", "S", 5.5, 3.85, "nightstand", "Oak nightstand", 0.46, 0.4, 0.5,
                  "oak-furniture", thickness=0.22)
    p.put_against("main", "W", 0.7, 1.9, "dresser", "Oak dresser", 0.9, 0.42, 0.8,
                  "oak-furniture")
    p.put("main", "rug", "Bedroom rug", 2.45, 3.6, 0, 2.6, 1.8, 0.012, "rug-jute",
          elevation=0.006, collision=False)

    # --- Hall Bath.
    p.put_against("main", "S", 5.5, 5.3, "bathtub", "Cast-iron tub", 1.65, 0.72, 0.58, "ceramic",
                  thickness=0.22)
    p.put_against("main", "W", 4.2, 2.0, "vanity", "Vanity with basin", 1.0, 0.5, 0.86,
                  "oak-furniture")
    p.put_against("main", "E", 6.4, 2.3, "toilet", "Toilet", 0.42, 0.68, 0.78, "ceramic")

    # --- Bedroom 4.
    p.put("main", "bed", "Queen bed with linen", 8.2, 4.335, 180, 1.65, 2.05, 0.55, "walnut")
    p.put_against("main", "S", 5.5, 6.95, "nightstand", "Oak nightstand", 0.46, 0.4, 0.5,
                  "oak-furniture", thickness=0.22)
    p.put_against("main", "S", 5.5, 9.45, "nightstand", "Oak nightstand", 0.46, 0.4, 0.5,
                  "oak-furniture", thickness=0.22)
    p.put_against("main", "W", 6.4, 1.9, "dresser", "Oak dresser", 0.9, 0.42, 0.8,
                  "oak-furniture")
    p.put("main", "rug", "Bedroom rug", 8.2, 3.6, 0, 2.6, 1.8, 0.012, "rug-jute",
          elevation=0.006, collision=False)

    # --- Rear patio and front stoop.
    p.deck("main", "Rear patio", [(-5.5, -9.8), (2.5, -9.8), (2.5, -5.5), (-5.5, -5.5)],
           elevation=0.26, thickness=0.14, material="concrete",
           railings=[((-5.5, -9.8), (-5.5, -5.5)), ((2.5, -5.5), (2.5, -9.8)),
                     ((-5.5, -9.8), (2.5, -9.8))])
    p.put("main", "patio-dining", "Patio dining set", 0.0, -7.5, 0, 2.0, 1.6, 0.76,
          "oak-furniture", collision=False)
    p.put("main", "firepit", "Stone firepit", -3.4, -7.6, 0, 1.1, 1.1, 0.38, "rock")
    p.put("main", "deck-chair", "Patio chair", -3.4, -6.2, 0, 0.6, 0.62, 0.82, "linen-green")
    p.put("main", "deck-chair", "Patio chair", -3.4, -9.0, 180, 0.6, 0.62, 0.82, "linen-green")
    p.deck("main", "Front stoop", [(-0.9, 5.5), (1.0, 5.5), (1.0, 7.0), (-0.9, 7.0)],
           elevation=0.26, thickness=0.14, material="concrete",
           steps={"x": 0.05, "z": 7.0, "width": 1.5, "count": 2, "depth": 0.32})

    # --- Roofs: main gable over the house, smaller gable over the garage.
    p.gable("main", "roof-main", (-8.0, -5.5, 10.0, 5.5), lv["elev"], wall_height=H,
            ridge_axis="x", pitch=0.42, overhang=0.55, gable_overhang=0.4)
    p.gable("main", "roof-garage", (-14.2, -0.8, -8.0, 5.5), lv["elev"], wall_height=H,
            ridge_axis="z", pitch=0.42, overhang=0.5, gable_overhang=0.35)

    # --- Cameras.
    p.camera("cam-plan", "Live model", (-16.5, 15.5, 20.5), (-2.0, 1.3, 0.5), 34.0, "orbit",
             "daylight", ["plan"], "Drawing-board companion view.")
    p.camera("cam-approach", "Approach", (-15.5, 4.8, 17.5), (-2.0, 2.2, 0.5), 40.0, "orbit",
             "golden", ["walkthrough", "comparison"], "Front facade, stoop and garage.")
    p.camera("cam-kitchen", "Kitchen", (-5.05, 1.92, -1.25), (-6.8, 1.3, -4.4), 62.0, "walk",
             "golden", ["walkthrough", "comparison"], "Island kitchen with sink run.")
    p.camera("cam-living", "Living Room", (-1.1, 1.92, -3.0), (-3.0, 1.4, -4.8), 64.0, "walk",
             "golden", ["walkthrough", "comparison"], "Family room and fireplace.")
    p.camera("cam-deck", "Deck", (-3.0, 3.4, -15.0), (-1.0, 2.0, -4.0), 46.0, "orbit",
             "golden", ["walkthrough", "comparison", "reveal"], "Rear patio and garden facade.")
    p.camera("cam-cutaway", "Cutaway", (-3.0, 3.4, -15.0), (-1.0, 2.0, -4.0), 46.0, "orbit",
             "golden", ["build", "reveal", "comparison"], "Fixed view for the section sweep.")
    p.camera("cam-build", "Build overview", (-16.0, 9.5, 16.0), (-2.0, 2.0, 0.0), 42.0, "orbit",
             "golden", ["build", "comparison"], "Three-quarter build overview.")

    p.site(radius=46.0, clearing=18.0, trees=36, seed=57, path=((-11.1, 6.4), (-10.6, 27.0), 3.2))
    path = p.write(ROOT)
    print("wrote", path)


if __name__ == "__main__":
    main()
