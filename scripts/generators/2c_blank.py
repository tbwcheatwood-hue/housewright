#!/usr/bin/env python3
"""Generator: Blank Custom Lot Starter (0 sq ft).

An empty graded lot with a solar-neutral orientation, a default material theme and environment
preset, and site.lot metadata (lot size and setbacks in feet) for plan markers.
"""
import json
import os

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT = os.path.join(ROOT, "projects")


def build_blank():
    return {
        "schemaVersion": 2,
        "id": "blank-custom-lot",
        "name": "Blank Custom Lot",
        "subtitle": "Start from an empty lot",
        "description": "A clean graded lot with a reference grid and setback markers, ready to draw your own plan from scratch.",
        "displayUnits": "imperial",
        "builtIn": True,
        "style": "Blank Lot",
        "footprintLabel": "60 × 120 ft lot",
        "materialTheme": "craftsman_warm",
        "environmentPreset": "suburban_lawn",
        "levels": [
            {
                "id": "main", "name": "Main floor", "elevation_mm": 300,
                "ceiling_height_mm": 2700, "floor_thickness_mm": 300,
                "foundation_type": "slab-on-grade",
            }
        ],
        "walls": [],
        "openings": [],
        "rooms": [],
        "furniture": [],
        "decks": [],
        "roofs": [],
        "stairs": [],
        "mepNodes": [],
        "mepRuns": [],
        "underlays": [],
        "cameras": [
            {
                "id": "cam-plan", "name": "Live model", "purpose": "The drawing-board companion view.",
                "position": [-8.0, 13.5, 12.0], "target": [0.0, 0.3, 0.0],
                "fov": 40.0, "mode": "orbit", "lighting": "daylight", "tags": ["plan"],
            },
            {
                "id": "cam-approach", "name": "Lot view", "purpose": "Three-quarter view of the empty lot.",
                "position": [-11.0, 4.6, 14.0], "target": [0.0, 0.9, 0.0],
                "fov": 42.0, "mode": "orbit", "lighting": "golden", "tags": ["walkthrough"],
            },
            {
                "id": "cam-build", "name": "Build overview", "purpose": "Three-quarter view for stages and sections.",
                "position": [-12.5, 8.2, 15.5], "target": [0.0, 1.0, 0.0],
                "fov": 40.0, "mode": "orbit", "lighting": "golden", "tags": ["build"],
            },
            {
                "id": "cam-cutaway", "name": "Cutaway", "purpose": "Fixed outdoor camera for the section sweep.",
                "position": [-11.0, 4.6, 14.0], "target": [0.0, 0.9, 0.0],
                "fov": 42.0, "mode": "orbit", "lighting": "golden", "tags": ["build", "reveal"],
            },
        ],
        "defaultCameraId": "cam-approach",
        "planCameraId": "cam-plan",
        "site": {
            "radius": 46.0,
            "treeCount": 20,
            "seed": 23,
            "clearingRadius": 14.0,
            "path": {"start": [0.6, 6.0], "end": [0.8, 24.0], "width": 1.75},
            "lot": {"width_ft": 60, "depth_ft": 120, "front_ft": 25, "rear_ft": 20, "side_ft": 8},
        },
    }


def main():
    path = os.path.join(OUT, "blank-custom-lot.housewright.json")
    with open(path, "w", encoding="utf-8") as f:
        json.dump(build_blank(), f, indent=2)
        f.write("\n")
    print("wrote", path)


if __name__ == "__main__":
    main()
