#!/usr/bin/env python3
"""Generator: Mid-Century Modern Pavilion (~1,850 sq ft, 2 bed / 2 bath, 1 story).

Low L-shaped volume wrapping a paved courtyard: a north bar (lounge, kitchen & dining, primary
suite, entry hall) and an east wing (hall, second bedroom, studio, second bath).
"""
import importlib.util
import os

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("hw2a_base", os.path.join(HERE, "2a_build_houses.py"))
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
Plan = base.Plan
FLOOR_Y, EYE = base.FLOOR_Y, base.EYE


def build_pavilion():
    p = Plan(
        "mid-century-pavilion", "Mid-Century Modern Pavilion",
        "Two bedrooms · two baths · one story",
        "A low horizontal pavilion with wide overhangs, a glass-walled lounge and kitchen facing "
        "an L-shaped courtyard, a hearth lounge, an entry gallery and a quiet studio wing.",
        "Mid-Century Modern", "mid_century", "desert_mesa",
    )
    # North bar: x 0..19, z 0..6.0. East wing: x 11..19, z 6.0..14.0. Courtyard: x 0..11, z 6..14.
    p.room_rect("living", 0.0, 0.0, 7.0, 6.0)
    p.room_rect("kitchen", 7.0, 0.0, 11.0, 6.0)
    p.room_rect("bed1", 11.0, 0.0, 15.4, 3.4)
    p.room_rect("bath1", 15.4, 0.0, 19.0, 3.4)
    p.room_rect("hall", 11.0, 3.4, 13.6, 6.0)
    p.room_rect("closet", 13.6, 3.4, 19.0, 6.0)
    p.room_rect("east_hall", 11.0, 6.0, 12.4, 14.0)
    p.room_rect("bed2", 12.4, 6.0, 19.0, 9.8)
    p.room_rect("studio", 12.4, 9.8, 15.2, 14.0)
    p.room_rect("bath2", 15.2, 9.8, 19.0, 14.0)

    p.define_room("living", "room-living", "Living Lounge", "oak-floor")
    p.define_room("kitchen", "room-kitchen", "Kitchen & Dining", "oak-floor")
    p.define_room("bed1", "room-bed1", "Primary Bedroom", "oak-floor")
    p.define_room("bath1", "room-bath1", "Primary Bath", "bath-tile")
    p.define_room("hall", "room-hall", "Entry Gallery", "concrete")
    p.define_room("closet", "room-closet", "Walk-in Closet", "oak-floor")
    p.define_room("east_hall", "room-hall2", "Garden Hall", "concrete")
    p.define_room("bed2", "room-bed2", "Bedroom 2", "oak-floor")
    p.define_room("studio", "room-studio", "Studio Office", "concrete")
    p.define_room("bath2", "room-bath2", "Bath 2", "bath-tile")
    p.build_walls_and_rooms()

    # --- Exterior glazing: glass walls along the L-shaped courtyard and view sides.
    # Lounge -> courtyard (south wall z=6, x 0..7).
    p.opening("h", 6.0, 1.8, "slider", 2.8, 2.35, 0.03, "Lounge courtyard sliders")
    p.opening("h", 6.0, 5.0, "slider", 2.8, 2.35, 0.03, "Lounge courtyard sliders 2")
    # Kitchen & dining -> courtyard (south wall z=6, x 7..11).
    p.opening("h", 6.0, 9.0, "slider", 2.4, 2.35, 0.03, "Dining courtyard sliders")
    # Lounge north windows (z=0, x 0..7).
    p.opening("h", 0.0, 4.0, "window", 1.6, 1.2, 0.85, "Lounge north window")
    p.opening("h", 0.0, 6.0, "window", 1.2, 1.2, 0.85, "Lounge north window 2")
    # Lounge west windows (x=0, z 0..6).
    p.opening("v", 0.0, 2.0, "window", 1.6, 1.2, 0.85, "Lounge west window")
    p.opening("v", 0.0, 4.4, "window", 1.4, 1.2, 0.85, "Lounge west window 2")
    # Kitchen north window over sink (z=0, x 7..11).
    p.opening("h", 0.0, 8.5, "window", 1.2, 0.95, 1.05, "Kitchen sink window")
    # Primary bedroom north window (z=0, x 11..15.4).
    p.opening("h", 0.0, 13.2, "window", 1.8, 1.35, 0.85, "Primary bedroom window")
    # Primary bath north + east windows.
    p.opening("v", 19.0, 2.6, "window", 0.8, 0.9, 1.1, "Primary bath east window")
    p.opening("h", 0.0, 18.2, "window", 0.7, 0.8, 1.3, "Primary bath north window")
    # Bedroom 2 east window (x=19, z 6..9.8).
    p.opening("v", 19.0, 7.0, "window", 1.6, 1.35, 0.85, "Bedroom 2 east window")
    # Garden hall: glazed entry door and window on the courtyard side (x=11, z 6..14).
    p.opening("v", 11.0, 8.2, "door", 0.9, 2.1, 0.02, "Garden hall entry door", hinge="end")
    p.opening("v", 11.0, 11.0, "window", 0.9, 1.2, 0.95, "Garden hall courtyard window")
    # South end (z=14): hall, studio, bath windows.
    p.opening("h", 14.0, 11.7, "window", 0.8, 1.2, 0.9, "Garden hall south window")
    p.opening("h", 14.0, 13.8, "window", 1.6, 1.15, 0.95, "Studio south window")
    p.opening("h", 14.0, 16.9, "window", 1.0, 0.75, 1.35, "Bath 2 south window")
    # Bath 2 east window.
    p.opening("v", 19.0, 12.2, "window", 0.8, 0.8, 1.2, "Bath 2 east window")

    # --- Interior doors and cased openings.
    p.opening("v", 7.0, 2.6, "opening", 1.8, 2.3, 0.0, "Lounge to kitchen opening")
    p.opening("v", 11.0, 4.6, "opening", 1.0, 2.2, 0.0, "Kitchen to entry gallery opening")
    p.opening("h", 3.4, 12.3, "door", 0.9, 2.1, 0.0, "Primary bedroom door", hinge="start")
    p.opening("v", 15.4, 1.7, "door", 0.8, 2.1, 0.0, "Primary bath door", hinge="start")
    p.opening("h", 3.4, 14.6, "door", 0.8, 2.1, 0.0, "Walk-in closet door", hinge="end")
    p.opening("v", 13.6, 4.7, "door", 0.8, 2.1, 0.0, "Closet hall door", hinge="start")
    p.opening("h", 6.0, 11.7, "opening", 1.0, 2.2, 0.0, "Entry gallery to garden hall")
    p.opening("v", 12.4, 7.6, "door", 0.9, 2.1, 0.0, "Bedroom 2 door", hinge="start")
    p.opening("v", 12.4, 11.6, "door", 0.9, 2.1, 0.0, "Studio door", hinge="start")
    p.opening("h", 9.8, 17.1, "door", 0.8, 2.1, 0.0, "Bath 2 door", hinge="end")

    # --- Living Lounge (clear x 0.11..6.94, z 0.11..5.94)
    p.F("living-fireplace", "fireplace", "Concrete hearth fireplace", 1.4, 0.39, 0, 1.8, 0.50, 1.7, "concrete")
    p.rug("living-rug", "Wool flatweave rug", 4.6, 2.6, 3.6, 2.6)
    p.F("living-sofa", "sofa", "Oatmeal linen sofa", 4.6, 0.72, 0, 2.4, 0.95, 0.86, "linen")
    p.F("living-coffee", "coffee-table", "Walnut coffee table", 4.6, 2.1, 0, 1.2, 0.6, 0.40, "walnut")
    p.F("living-bowl", "decor", "Ceramic bowl", 4.6, 2.1, 0, 0.34, 0.34, 0.13, "ceramic", collision=False, elevation=0.405)
    p.F("living-armchair", "armchair", "Forest linen armchair", 1.4, 2.15, 180, 0.82, 0.84, 0.84, "linen-green")
    p.F("living-side", "side-table", "Walnut side table", 0.55, 2.15, 0, 0.46, 0.46, 0.52, "walnut")
    p.F("living-lamp", "floor-lamp", "Smoked steel floor lamp", 6.55, 0.55, 0, 0.38, 0.38, 1.55, "smoked-metal")
    p.plant("living-plant", 6.35, 5.45, 1.1)

    # --- Kitchen & Dining (clear x 7.06..10.94, z 0.11..5.94)
    p.F("kit-fridge", "fridge", "Refrigerator", 7.45, 1.5, 90, 0.88, 0.72, 2.15, "smoked-metal")
    p.F("kit-sink", "kitchen-run", "Sink run & upper cabinets", 8.5, 0.46, 0, 1.6, 0.64, 0.92, "walnut", variant="sink")
    p.F("kit-range", "range", "Induction range & hood", 10.0, 0.48, 0, 0.76, 0.66, 0.92, "smoked-metal", variant="range")
    p.F("kit-island", "kitchen-island", "Walnut island", 9.0, 2.3, 0, 2.4, 0.95, 0.93, "walnut")
    p.F("kit-stool-a", "barstool", "Walnut barstool", 8.2, 3.05, 180, 0.44, 0.44, 1.0, "walnut")
    p.F("kit-stool-b", "barstool", "Walnut barstool", 9.0, 3.05, 180, 0.44, 0.44, 1.0, "walnut")
    p.F("kit-stool-c", "barstool", "Walnut barstool", 9.8, 3.05, 180, 0.44, 0.44, 1.0, "walnut")
    p.P("kit-pendant-a", "Island pendant", 8.2, 2.3, 0.36, 0.36, 0.34, 1.94)
    p.P("kit-pendant-b", "Island pendant", 9.0, 2.3, 0.36, 0.36, 0.34, 1.94)
    p.P("kit-pendant-c", "Island pendant", 9.8, 2.3, 0.36, 0.36, 0.34, 1.94)
    p.F("dining-table", "dining-table", "Walnut dining table", 8.3, 4.8, 0, 1.4, 0.8, 0.75, "walnut")
    p.F("dining-chair-n", "dining-chair", "Dining chair", 8.3, 4.15, 0, 0.46, 0.48, 0.86, "walnut")
    p.F("dining-chair-s", "dining-chair", "Dining chair", 8.3, 5.45, 180, 0.46, 0.48, 0.86, "walnut")
    p.F("dining-bench", "dining-bench", "Dining bench", 9.45, 4.8, 90, 1.5, 0.36, 0.46, "walnut")
    p.P("dining-pendant", "Dining pendant", 8.3, 4.8, 0.38, 0.38, 0.30, 2.02)
    p.plant("kit-plant", 10.55, 5.4, 0.7)

    # --- Primary Bedroom (clear x 11.06..15.34, z 0.11..3.34)
    p.rug("bed1-rug", "Wool rug", 13.2, 1.9, 2.8, 2.0)
    p.F("bed1-bed", "king-bed", "Walnut king bed", 13.2, 1.14, 0, 1.93, 2.05, 0.55, "walnut")
    p.F("bed1-night-a", "nightstand", "Walnut nightstand", 11.8, 0.35, 0, 0.46, 0.40, 0.50, "walnut")
    p.F("bed1-night-b", "nightstand", "Walnut nightstand", 14.6, 0.35, 0, 0.46, 0.40, 0.50, "walnut")
    p.F("bed1-dresser", "dresser", "Walnut dresser", 11.32, 2.5, -90, 1.2, 0.46, 0.8, "walnut")

    # --- Primary Bath (clear x 15.46..18.89, z 0.11..3.34)
    p.F("bath1-vanity", "double-vanity", "Double walnut vanity", 16.8, 0.415, 0, 1.8, 0.55, 0.9, "walnut")
    p.F("bath1-toilet", "toilet", "Toilet", 18.52, 0.9, -90, 0.42, 0.68, 0.78, "ceramic")
    p.F("bath1-shower", "shower", "Glass shower", 16.25, 2.86, 180, 1.2, 0.9, 2.1, "bath-tile")
    p.F("bath1-tub", "freestanding-tub", "Freestanding tub", 17.9, 2.86, 0, 1.7, 0.8, 0.6, "ceramic")

    # --- Walk-in Closet (clear x 13.66..18.89, z 3.46..5.94)
    p.F("closet-shelf-a", "closet-shelving", "Closet shelving", 16.0, 5.585, 180, 2.2, 0.55, 2.1, "walnut")
    p.F("closet-shelf-b", "closet-shelving", "Closet shelving", 18.585, 4.4, -90, 1.4, 0.55, 2.1, "walnut")

    # --- Bedroom 2 (clear x 12.46..18.89, z 6.06..9.74)
    p.rug("bed2-rug", "Wool rug", 16.0, 8.1, 2.6, 2.0)
    p.F("bed2-bed", "bed", "Walnut bed with linen", 16.4, 7.085, 0, 1.7, 2.05, 0.55, "walnut")
    p.F("bed2-night-a", "nightstand", "Walnut nightstand", 14.95, 6.36, 0, 0.46, 0.40, 0.50, "walnut")
    p.F("bed2-night-b", "nightstand", "Walnut nightstand", 17.85, 6.36, 0, 0.46, 0.40, 0.50, "walnut")
    p.F("bed2-dresser", "dresser", "Walnut dresser", 13.6, 9.48, 180, 1.2, 0.46, 0.8, "walnut")
    p.F("bed2-chair", "armchair", "Linen reading chair", 18.3, 8.6, -90, 0.82, 0.84, 0.84, "linen")

    # --- Studio Office (clear x 12.46..15.14, z 9.86..13.89)
    p.F("studio-desk", "workbench", "Walnut drafting desk", 13.8, 13.535, 180, 1.5, 0.65, 0.9, "walnut")
    p.F("studio-chair", "dining-chair", "Studio chair", 13.8, 12.65, 0, 0.46, 0.48, 0.86, "walnut")
    p.F("studio-armchair", "armchair", "Lounge chair", 13.6, 10.4, 0, 0.82, 0.84, 0.84, "linen-green")
    p.F("studio-lamp", "floor-lamp", "Floor lamp", 14.75, 11.2, 0, 0.38, 0.38, 1.55, "smoked-metal")
    p.plant("studio-plant", 12.85, 10.3, 0.6)

    # --- Bath 2 (clear x 15.26..18.89, z 9.86..13.89)
    p.F("bath2-vanity", "double-vanity", "Double vanity", 18.585, 11.0, -90, 1.8, 0.55, 0.9, "walnut")
    p.F("bath2-shower", "shower", "Glass shower", 15.74, 10.5, 90, 1.2, 0.9, 2.1, "bath-tile")
    p.F("bath2-tub", "freestanding-tub", "Freestanding tub", 16.9, 13.46, 0, 1.7, 0.8, 0.6, "ceramic")
    p.F("bath2-toilet", "toilet", "Toilet", 18.52, 13.0, -90, 0.42, 0.68, 0.78, "ceramic")

    # --- Garden hall accent plant (clear x 11.11..12.34, z 6.06..13.89)
    p.plant("east-hall-plant", 11.9, 13.3, 0.5)
    p.F("hall-console", "media-console", "Hall credenza", 11.7, 12.3, 90, 1.1, 0.4, 1.2, "walnut", collision=False)

    # --- Courtyard deck / patio (concrete paving, x 0..11, z 6..14)
    p.deck("courtyard", "Courtyard patio", 0.0, 6.0, 11.0, 14.0, mat="concrete", railings=[
        {"a": [0.0, 6.11], "b": [0.0, 14.0]},
        {"a": [0.0, 14.0], "b": [4.5, 14.0]},
        {"a": [6.5, 14.0], "b": [11.0, 14.0]},
    ], steps={"x": 5.5, "z": 14.0, "width": 2.0, "count": 2, "depth": 0.30})
    p.F("patio-dining", "patio-dining", "Courtyard dining set", 4.2, 10.4, 0, 2.0, 1.6, 0.76, "walnut")
    p.F("patio-firepit", "firepit", "Concrete firepit", 8.8, 11.6, 0, 1.1, 1.1, 0.38, "rock")
    p.F("patio-chair-a", "deck-chair", "Deck chair", 8.8, 10.2, 0, 0.60, 0.62, 0.82, "linen-green")
    p.F("patio-chair-b", "deck-chair", "Deck chair", 10.15, 11.6, -90, 0.60, 0.62, 0.82, "linen-green")
    p.F("patio-pergola", "pergola", "Shaded loggia pergola", 8.5, 7.9, 0, 3.2, 2.4, 2.7, "walnut", collision=False)
    p.plant("patio-plant-a", 0.6, 6.7, 0.9)
    p.plant("patio-plant-b", 10.4, 13.4, 0.8)

    # --- Low-pitch wide-overhang roofs: north bar and east wing merged by the solver.
    p.roof("roof-north", "gable", [0.0, 0.0, 19.0, 6.0], 3.30, 3.30 + 0.40 * 3.0,
           ridge_axis="x", overhang=1.0, gable_overhang=0.8, soffit="cedar")
    p.roof("roof-east", "gable", [11.0, 6.0, 19.0, 14.0], 3.30, 3.30 + 0.40 * 4.0,
           ridge_axis="z", overhang=1.0, gable_overhang=0.8, soffit="cedar")

    # --- Cameras
    p.standard_cameras(8.5, 7.0, 19.0, 14.0,
                       [7.35, FLOOR_Y + EYE, 4.1], [2.0, 1.4, 2.6],
                       [2.0, FLOOR_Y + EYE, 4.7], [4.8, 1.4, 1.2], extra_out=2.4)
    # Keep the kitchen camera clear of the island stool row; aim through the lounge opening.
    for cam in p.cameras:
        if cam["id"] == "cam-kitchen":
            cam["purpose"] = "From the kitchen through the lounge opening to the courtyard glass."
        if cam["id"] == "cam-living":
            cam["purpose"] = "Lounge, hearth and courtyard sliders."
    p.site = {
        "radius": 46.0, "treeCount": 18, "seed": 59, "clearingRadius": 16.0,
        "path": {"start": [5.5, 14.5], "end": [5.8, 24.0], "width": 1.6},
    }
    p.meta["footprintLabel"] = "62 × 46 ft"
    return p


def main():
    p = build_pavilion()
    print("wrote", p.write())


if __name__ == "__main__":
    main()
