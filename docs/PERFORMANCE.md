# Housewright performance

All numbers below come from `scripts/profile.sh`. Nothing in this file is estimated or synthesized.

## Test machine and settings

- CPU: AMD Ryzen 7 9800X3D 8-Core (16 threads), 32 GB RAM, Linux 26.
- GPU: NVIDIA GeForce RTX 5060 Ti, Vulkan, Godot **4.8-stable** Forward+.
- Window 1600x1000; larger render sizes are rendered offscreen (`rendered_offscreen_larger_than_window: true`).
- Vsync disabled for the process; timers are wall-clock frame deltas of the live renderer.
- Latest run: **2026-12-20 16:20:13 – 16:22:49** (local time), `DISPLAY=:0 bash scripts/profile.sh`, exit 0.
- Raw results: `docs/perf/perf-<preset>-<size>.json` (9 files) and `docs/perf/logs/`.
- Earlier baseline (pre-Phase-5, same machine, 2026-12-20 04:38–04:41): keep in mind the
  comparison section below. Baseline JSON was overwritten by the new run; the comparison numbers
  are taken from the previous revision of this document and the baseline files recorded in that
  session.

## Method

`profile.sh` launches the app once per preset/resolution combination (`edit`, `showcase`,
`capture` × `1920x1080`, `2560x1440`, `3840x2160`) and drives a fixed six-pose sequence with
instant cuts: `approach`, `kitchen`, `living`, `deck`, `cutaway`, `build_overview_framing`.
Each pose settles for 0.9 s, then holds and measures for 1.8 s (so the 1080p runs measure 360
frames per pose, 2160 per run). Presets map to the app quality presets (MSAA 2x for Showcase,
4x for Capture) and enable the extra effects of that quality level. Values vary run to run.

The scene is the demo Woodland Cabin after Phase 2/3:

- 7 walls, 14 openings, 48 furniture pieces, 132 instanced trees, no missing assets.
- 953 mesh nodes in the house, 6 MultiMesh batches holding 318 instances of repeated framing/trim
  (studs, plates, joists, rafters, seams, deck parts); 248 structural members; 44 rafters, 1 ridge;
  878 pickables. The profile report counts 982 mesh nodes in the whole profiled scene (down from
  1209 before batching).
- Takeoff demo: 27 line items, $37,469.83. IRC demo: 4 warnings, 0 errors. Clashes demo: 0.

## Results (2026-12-20, after Phase 2/3)

| Preset | Resolution | MSAA | FPS avg | Avg ms | p50 ms | p95 ms | p99 ms | Max ms | VRAM MB | Frames | Draw calls (isolated pose) |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Edit | 1920x1080 | off | 333.87 | 2.995 | 2.935 | 4.434 | 4.578 | 6.158 | 694.0 | 2160 | 12 |
| Edit | 2560x1440 | off | 224.39 | 4.456 | 4.443 | 6.883 | 7.004 | 10.582 | 759.1 | 1986 | 12 |
| Edit | 3840x2160 | off | 125.40 | 7.975 | 8.409 | 13.757 | 15.306 | 15.781 | 941.4 | 1267 | 12 |
| Showcase | 1920x1080 | 2x | 281.45 | 3.553 | 3.549 | 4.766 | 4.934 | 8.289 | 829.6 | 2160 | 16 |
| Showcase | 2560x1440 | 2x | 190.63 | 5.246 | 5.437 | 7.244 | 7.316 | 10.021 | 984.4 | 1871 | 16 |
| Showcase | 3840x2160 | 2x | 103.91 | 9.623 | 10.729 | 14.985 | 15.082 | 15.284 | 1415.4 | 1104 | 16 |
| Capture | 1920x1080 | 4x | 270.67 | 3.695 | 3.768 | 4.806 | 4.878 | 8.900 | 893.3 | 2160 | 16 |
| Capture | 2560x1440 | 4x | 180.77 | 5.532 | 5.759 | 7.571 | 7.631 | 9.360 | 1101.3 | 1789 | 16 |
| Capture | 3840x2160 | 4x | 99.21 | 10.080 | 11.177 | 15.713 | 15.807 | 18.187 | 1686.3 | 1066 | 16 |

"Draw calls (isolated pose)" is `draw_calls_last_pose` in the JSON, which is the final
`build_overview_framing` pose with the curtain isolation (only framing shown).

## Comparison with the pre-Phase-5 baseline

Same machine, same scripts, earlier the same day. Scene before batching: 1209 mesh nodes and 390
draw calls in the isolated pose (305 at Edit).

| Run | Baseline FPS | New FPS | Change | Baseline p95 ms | New p95 ms | Draw calls | VRAM MB |
| --- | ---: | ---: | ---: | ---: | ---: | --- | --- |
| Edit 1080p | 335.95 | 333.87 | -0.62 % | 4.40 | 4.43 | 305 → 12 | 694.1 → 694.0 |
| Edit 1440p | 224.39 | 224.39 | 0.00 % | 6.90 | 6.88 | 305 → 12 | 759.3 → 759.1 |
| Edit 4K | 125.32 | 125.40 | +0.06 % | 13.77 | 13.76 | 305 → 12 | 941.6 → 941.4 |
| Showcase 1080p | 274.68 | 281.45 | +2.46 % | 4.84 | 4.77 | 390 → 16 | 829.7 → 829.6 |
| Showcase 1440p | 183.49 | 190.63 | +3.89 % | 7.59 | 7.24 | 390 → 16 | 984.6 → 984.4 |
| Showcase 4K | 50.34 | 103.91 | +106.42 % | 34.22 | 14.98 | 390 → 16 | 1415.5 → 1415.4 |
| Capture 1080p | 260.17 | 270.67 | +4.04 % | 5.09 | 4.81 | 390 → 16 | 893.5 → 893.3 |
| Capture 1440p | 172.63 | 180.77 | +4.72 % | 8.03 | 7.57 | 390 → 16 | 1101.5 → 1101.3 |
| Capture 4K | 96.04 | 99.21 | +3.30 % | 16.05 | 15.71 | 390 → 16 | 1686.5 → 1686.3 |

How to read it:

- Showcase and Capture are slightly faster (+2.5 % to +4.7 %) at 1080p/1440p with the same
  VRAM. Edit runs are flat: the -0.62 % at 1080p is within run-to-run noise (average frame time
  differs by 0.02 ms and p95 by 0.03 ms).
- **Showcase 4K doubled in average FPS, but mostly because the old tail went away.** The baseline
  Showcase 4K run had p95 34.22 ms against p50 10.96 ms (a heavy tail); the new run has p50
  10.73 ms and p95 14.98 ms. The p50 is almost unchanged, so do not count the +106 % as a general
  speed-up. The earlier heavy tail did not reproduce in this run; its cause was not identified.
- **Draw calls and mesh count dropped as designed.** With MultiMesh batching, the isolated framing
  pose uses 12/16 draw calls (Edit/Showcase) instead of 305/390, and per-pose draw calls in the
  Showcase 1080p run are about 20% lower:

| Pose (Showcase 1080p) | Baseline draw calls | New draw calls | Primitives (new) | FPS (new) | Avg ms | p95 ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| approach | 2565 | 2064 | 267559 | 290.36 | 3.444 | 3.980 |
| kitchen | 3142 | 2524 | 295251 | 217.64 | 4.595 | 4.896 |
| living | 2898 | 2316 | 287329 | 216.21 | 4.625 | 4.828 |
| deck | 2847 | 2274 | 278779 | 280.48 | 3.565 | 3.627 |
| cutaway | 2895 | 2322 | 281523 | 282.47 | 3.540 | 3.670 |
| build_overview_framing | 390 | 16 | 8570 | 645.66 | 1.549 | 1.612 |

- VRAM is unchanged within 0.4 MB in every run: the new multi-storey, MEP, roof, IRC/clash and
  takeoff code adds no GPU-resident data to the demo scene.

## Limits of these measurements

- Wall-clock frame deltas from a live renderer, not GPU/CPU profiler timings. No frame capture,
  no per-pass breakdown.
- The window is visible on the desktop (`DISPLAY=:0`); compositor activity, other desktop apps and
  thermal state can add noise. Run-to-run variance at 1080p is about ±1–2 %.
- Offscreen sizes larger than the window take a different path (render-to-texture at the requested
  size) and include the readback/copy at swap time.
- The scene is the demo cabin only: one storey, 7 walls, 14 openings, 48 furniture pieces, no
  modelled MEP entities (the demo has illustrative routes in the builder only). Results for a
  multi-storey project with many MEP runs, glTF imports, SDFGI/VoxelGI or solar study are not
  measured here.
- Non-demo presets (`edit`/`showcase`/`capture`) change quality settings, not content. The
  profile run does not exercise the MCP server, photo capture, 360° panorama export, DXF/SVG/glTF
  export or the AI vision trace.
- One run per configuration; treat small deltas as noise and repeat before drawing conclusions.
