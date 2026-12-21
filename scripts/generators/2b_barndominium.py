#!/usr/bin/env python3
"""Barndominium / Shop House template generator (Wave 2B)."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from importlib import import_module
lib = import_module("2b_lib")
Project = lib.Project

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))


def main():
    p = Project(
        "barndominium-shop-house",
        "Barndominium Shop House",
        "2 bedrooms · 2 baths · 2-bay shop",
        "A metal-clad barndominium: open kitchen and living quarters with two bedrooms and two "
        "baths separated by a fire-rated wall from a wide two-bay mechanic and woodshop with "
        "ribbed steel siding, concrete floors and heavy workbenches.",
        "Barndominium", "barndominium_industrial", "coastal_meadow", "69 × 39 ft",
    )
    lv = p.level("main", "Main floor", 300, 3200)
    H = 3.2
    ext = p.ext_rect("main", -10.5, -6.0, 10.5, 6.0, height=H, ext="cedar", inn="plaster")
    n, e, s, w = ext["n"], ext["e"], ext["s"], ext["w"]

    # --- Interior walls.
    fire = p.wall("main", (-0.5, -6.0), (-0.5, 6.0), 0.20, "interior", "concrete", "plaster",
                  H, "Fire-rated shop partition")
    w_liv = p.wall("main", (-4.9, -6.0), (-4.9, 6.0), 0.12, "interior", "plaster", "plaster",
                   H, "Living quarters partition")
    w_b2 = p.wall("main", (-4.9, -3.2), (-0.5, -3.2), 0.12, "interior", "plaster", "plaster",
                  H, "Bedroom 2 south wall")
    w_mud = p.wall("main", (-4.9, -1.0), (-0.5, -1.0), 0.12, "interior", "plaster", "plaster",
                   H, "Mudroom south wall")
    w_hb = p.wall("main", (-4.9, 0.8), (-0.5, 0.8), 0.12, "interior", "plaster", "plaster",
                  H, "Hall bath south wall")
    w_pb = p.wall("main", (-4.9, 2.8), (-0.5, 2.8), 0.12, "interior", "plaster", "plaster",
                  H, "Primary bath south wall")

    # --- Exterior openings.
    # North wall: kitchen window, great room window, bedroom 2 egress window, shop high windows.
    p.window(n, -9.4, 1.3, 1.15, 1.0, "Great room kitchen window")
    p.window(n, -6.1, 1.4, 1.2, 0.85, "Great room north window")
    p.window(n, -2.7, 1.5, 1.2, 0.8, "Bedroom 2 north window")
    p.window(n, 2.5, 1.8, 0.9, 1.7, "Shop north window A")
    p.window(n, 7.5, 1.8, 0.9, 1.7, "Shop north window B")
    # East wall: shop side window.
    p.window(e, -2.0, 1.6, 0.9, 1.7, "Shop east window")
    # South wall: living entry door, great room window, primary bedroom window, two garage bays.
    p.door(s, -7.5, 1.0, 2.1, label="Front entry door", hinge="start")
    p.window(s, -5.7, 1.1, 1.2, 0.9, "Great room south window")
    p.window(s, -2.7, 1.5, 1.2, 0.8, "Primary bedroom south window")
    p.gap(s, 2.3, 4.0, 2.6, label="Shop bay 1 garage opening")
    p.gap(s, 7.7, 4.0, 2.6, label="Shop bay 2 garage opening")
    # West wall: kitchen/dining and living windows.
    p.window(w, -4.5, 1.4, 1.2, 0.85, "Great room west window")
    p.window(w, 2.5, 1.8, 1.3, 0.75, "Living room west window")

    # --- Interior doors.
    p.door(w_liv, -4.6, 0.9, 2.1, label="Bedroom 2 door")
    p.door(w_liv, -2.1, 0.9, 2.1, label="Mudroom door")
    p.door(w_liv, -0.1, 0.8, 2.1, label="Hall bath door")
    p.door(w_liv, 4.6, 0.9, 2.1, label="Primary bedroom door")
    p.door(w_pb, -2.9, 0.8, 2.1, label="Primary bath door")
    p.door(fire, -2.1, 0.9, 2.1, label="Shop entry door")

    # --- Rooms.
    p.room("main", "Great Room", (-7.7, 0.0), "oak-floor")
    p.room("main", "Bedroom 2", (-2.7, -4.5), "oak-floor")
    p.room("main", "Mudroom & Laundry", (-2.6, -2.1), "concrete")
    p.room("main", "Hall Bath", (-2.5, -0.1), "bath-tile")
    p.room("main", "Primary Bath", (-2.6, 1.8), "bath-tile")
    p.room("main", "Primary Bedroom", (-2.7, 4.4), "oak-floor")
    p.room("main", "Shop", (5.0, 0.0), "concrete")

    # --- Great Room furniture.
    gx = "main"
    # Kitchen along the north wall.
    p.put_against(gx, "N", -6.0, -9.5, "kitchen-run", "Sink run & uppers", 1.5, 0.64, 0.92,
                  "oak-furniture", thickness=0.22, variant="sink")
    p.put_against(gx, "N", -6.0, -8.05, "range", "Range & hood", 0.76, 0.66, 0.92,
                  "smoked-metal", thickness=0.22, variant="range")
    p.put_against(gx, "N", -6.0, -6.95, "kitchen-run", "Base cabinets", 1.0, 0.64, 0.92,
                  "oak-furniture", thickness=0.22, variant="base")
    p.put_against(gx, "N", -6.0, -5.55, "fridge", "Refrigerator", 0.9, 0.72, 2.15,
                  "smoked-metal", thickness=0.22)
    p.put(gx, "kitchen-island", "Shop-house island", -7.3, -4.2, 0, 2.3, 0.95, 0.93,
          "oak-furniture", uid="island", variant="island")
    for i, sx in enumerate((-8.1, -7.3, -6.5)):
        p.put(gx, "barstool", "Bar stool", sx, -3.42, 0, 0.44, 0.44, 1.0, "oak-furniture")
    for i, sx in enumerate((-8.0, -7.3, -6.6)):
        p.put(gx, "pendant", "Island pendant", sx, -4.2, 0, 0.36, 0.36, 0.34, "smoked-metal",
              elevation=2.0, collision=False)
    # Dining.
    p.put(gx, "dining-table", "Reclaimed oak dining table", -7.6, -1.2, 0, 1.9, 0.95, 0.75,
          "oak-furniture")
    for cx, cz, rot in ((-8.1, -2.0, 0), (-7.1, -2.0, 0), (-8.1, -0.4, 180), (-7.1, -0.4, 180),
                        (-9.0, -1.2, 90), (-6.2, -1.2, -90)):
        p.put(gx, "dining-chair", "Dining chair", cx, cz, rot, 0.46, 0.48, 0.86, "oak-furniture")
    p.put(gx, "pendant", "Dining pendant", -7.6, -1.2, 0, 0.42, 0.42, 0.32, "smoked-metal",
          elevation=2.1, collision=False)
    # Living (south half).
    p.put(gx, "rug", "Natural jute rug", -7.7, 3.4, 0, 3.6, 2.7, 0.012, "rug-jute",
          elevation=0.006, collision=False)
    p.put_against(gx, "W", -10.5, 3.2, "media-console", "Media console & wall TV", 1.8, 0.45,
                  1.5, "oak-furniture", thickness=0.22)
    p.put(gx, "sofa", "Charcoal leather sofa", -6.9, 3.2, -90, 2.3, 0.95, 0.86, "linen")
    p.put(gx, "coffee-table", "Timber coffee table", -8.5, 3.2, 90, 1.1, 0.6, 0.4,
          "oak-furniture")
    p.put(gx, "armchair", "Leather armchair", -5.7, 4.4, 0, 0.82, 0.84, 0.84, "linen-green")
    p.put(gx, "floor-lamp", "Steel floor lamp", -10.0, 5.3, 0, 0.38, 0.38, 1.55, "smoked-metal")
    p.put(gx, "plant", "Fiddle-leaf fig", -5.4, 5.3, 0, 0.55, 0.55, 1.4, "terracotta")

    # --- Bedroom 2.
    p.put("main", "bed", "Queen bed with linen", -3.3, -4.315, 180, 1.6, 2.05, 0.55, "walnut")
    p.put_against("main", "E", -0.5, -4.4, "dresser", "Oak dresser", 0.9, 0.42, 0.8,
                  "oak-furniture", thickness=0.20)
    p.put("main", "rug", "Bedroom runner rug", -3.3, -4.32, 0, 2.2, 1.35, 0.012, "rug-jute",
          elevation=0.006, collision=False)

    # --- Mudroom & Laundry.
    p.put_against("main", "N", -3.2, -3.8, "washer", "Front-load washer", 0.68, 0.7, 0.95,
                  "ceramic")
    p.put_against("main", "N", -3.2, -3.06, "dryer", "Front-load dryer", 0.68, 0.7, 0.95,
                  "ceramic")
    p.put_against("main", "N", -3.2, -1.9, "utility-sink", "Utility sink", 0.6, 0.6, 1.15,
                  "ceramic")
    p.put_against("main", "S", -1.0, -3.5, "dining-bench", "Mudroom bench", 1.4, 0.36, 0.46,
                  "oak-furniture")

    # --- Hall Bath.
    p.put_against("main", "N", -1.0, -3.55, "vanity", "Vanity with basin", 1.0, 0.5, 0.86,
                  "oak-furniture")
    p.put_against("main", "S", 0.8, -3.1, "toilet", "Toilet", 0.42, 0.68, 0.78, "ceramic",
                  gap=0.03)
    p.put_against("main", "S", 0.8, -1.5, "bathtub", "Cast-iron tub", 1.65, 0.72, 0.58,
                  "ceramic", gap=0.03)

    # --- Primary Bath.
    p.put_against("main", "N", 0.8, -3.4, "double-vanity", "Double-sink vanity", 1.8, 0.55, 0.9,
                  "oak-furniture")
    p.put_against("main", "N", 0.8, -1.5, "toilet", "Toilet", 0.42, 0.68, 0.78, "ceramic",
                  gap=0.03)
    p.put_against("main", "S", 2.8, -1.45, "freestanding-tub", "Freestanding tub", 1.7, 0.8,
                  0.6, "ceramic", gap=0.03)

    # --- Primary Bedroom.
    p.put("main", "king-bed", "King bed with linen", -2.7, 4.83, 180, 1.93, 2.05, 0.55, "walnut")
    p.put_against("main", "S", 6.0, -4.15, "nightstand", "Oak nightstand", 0.46, 0.4, 0.5,
                  "oak-furniture", thickness=0.22)
    p.put_against("main", "S", 6.0, -1.1, "nightstand", "Oak nightstand", 0.46, 0.4, 0.5,
                  "oak-furniture", thickness=0.22)
    p.put_against("main", "E", -0.5, 3.35, "dresser", "Oak dresser", 0.9, 0.42, 0.8,
                  "oak-furniture", thickness=0.20)
    p.put("main", "rug", "Wool bedroom rug", -2.7, 4.1, 0, 2.9, 2.0, 0.012, "rug-jute",
          elevation=0.006, collision=False)

    # --- Shop.
    p.put("main", "garage-door", "Shop bay 1 sectional door", 2.3, 5.84, 0, 4.0, 0.08, 2.6,
          "charcoal-metal", uid="barn-door-1", collision=True)
    p.put("main", "garage-door", "Shop bay 2 sectional door", 7.7, 5.84, 0, 4.0, 0.08, 2.6,
          "charcoal-metal", uid="barn-door-2", collision=True)
    p.put_against("main", "N", -6.0, 1.9, "workbench", "Heavy workbench", 2.0, 0.65, 0.9,
                  "oak-furniture", thickness=0.22)
    p.put_against("main", "N", -6.0, 7.6, "workbench", "Heavy workbench", 2.0, 0.65, 0.9,
                  "oak-furniture", thickness=0.22)
    p.put_against("main", "N", -6.0, 4.5, "tool-cabinet", "Rolling tool cabinet", 0.9, 0.5, 1.0,
                  "charcoal-metal", thickness=0.22)
    p.put_against("main", "N", -6.0, 9.5, "tool-cabinet", "Rolling tool cabinet", 0.9, 0.5, 1.0,
                  "charcoal-metal", thickness=0.22)
    p.put_against("main", "W", -0.5, 1.5, "utility-sink", "Shop utility sink", 0.6, 0.6, 1.15,
                  "ceramic", thickness=0.20)
    p.put_against("main", "W", -0.5, 3.2, "tool-cabinet", "Rolling tool cabinet", 0.9, 0.5, 1.0,
                  "charcoal-metal", thickness=0.20)
    p.put_against("main", "E", 10.5, 2.6, "workbench", "Heavy workbench", 2.0, 0.65, 0.9,
                  "oak-furniture", thickness=0.22)
    p.put_against("main", "E", 10.5, 0.2, "tool-cabinet", "Rolling tool cabinet", 0.9, 0.5, 1.0,
                  "charcoal-metal", thickness=0.22)

    # --- Front stoop deck.
    p.deck("main", "Front stoop", [(-8.6, 6.0), (-6.4, 6.0), (-6.4, 7.9), (-8.6, 7.9)],
           elevation=0.26, thickness=0.14, material="concrete",
           steps={"x": -7.5, "z": 7.9, "width": 1.6, "count": 2, "depth": 0.32})

    # --- Roof.
    p.gable("main", "roof-main", (-10.5, -6.0, 10.5, 6.0), lv["elev"], wall_height=H,
            ridge_axis="x", pitch=0.42, overhang=0.62, gable_overhang=0.46)

    # --- Cameras.
    p.camera("cam-plan", "Live model", (-17.5, 17.0, 22.0), (0.0, 1.4, 0.0), 34.0, "orbit",
             "daylight", ["plan"], "Drawing-board companion view.")
    p.camera("cam-approach", "Approach", (-17.0, 5.2, 17.5), (-2.0, 2.0, 0.0), 40.0, "orbit",
             "golden", ["walkthrough", "comparison"], "Barn frontage, shop bays and entry.")
    p.camera("cam-kitchen", "Kitchen", (-6.0, 1.92, -2.7), (-9.0, 1.5, -4.6), 62.0, "walk",
             "golden", ["walkthrough", "comparison"], "Open kitchen and island.")
    p.camera("cam-living", "Living Room", (-5.8, 1.92, 1.9), (-9.8, 1.4, 3.4), 62.0, "walk",
             "golden", ["walkthrough", "comparison"], "Living room and media wall.")
    p.camera("cam-deck", "Deck", (-3.0, 2.6, 12.5), (1.0, 2.0, 5.0), 46.0, "orbit", "golden",
             ["walkthrough", "comparison", "reveal"], "Shop bays and stoop from the front.")
    p.camera("cam-cutaway", "Cutaway", (-3.0, 2.6, 12.5), (1.0, 2.0, 5.0), 46.0, "orbit",
             "golden", ["build", "reveal", "comparison"], "Fixed view for the section sweep.")
    p.camera("cam-build", "Build overview", (-16.5, 9.0, 18.0), (0.0, 2.0, 0.5), 42.0, "orbit",
             "golden", ["build", "comparison"], "Three-quarter build overview.")

    p.site(radius=46.0, clearing=17.0, trees=24, seed=41, path=((-7.5, 8.0), (-7.2, 26.0), 1.5))
    path = p.write(ROOT)
    print("wrote", path)


if __name__ == "__main__":
    main()
