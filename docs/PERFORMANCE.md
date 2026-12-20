# Housewright performance measurements

These numbers come from the real Forward+ renderer on one machine. Every value below was read from
a JSON report written by `scripts/profile.gd`; the raw reports are in `docs/perf/`.

## Test machine

From the report files:

| Field | Value |
| --- | --- |
| GPU | NVIDIA GeForce RTX 5060 Ti (16 GB) |
| NVIDIA driver | 620.73.04 |
| Graphics API | Vulkan 1.4.357, Godot `forward_plus` renderer |
| CPU | AMD Ryzen 7 9800X3D 8-Core Processor (16 threads) |
| System memory | 30,620 MB |
| OS | Linux 26 (kernel) |
| Display | 1920x1080 desktop |
| Godot | 4.8-stable (official), mono build from `/snap/bin/godot-4` |
| App version | 0.1.0 |

## Method

- `scripts/profile.sh` runs `scripts/profile.gd` nine times: the three graphics presets
  (`edit`, `showcase`, `capture`) at three render sizes (1920x1080, 2560x1440, 3840x2160).
- Each run loads the real `HWSceneView` with the demo Woodland Cabin project in a window of
  640x400. The 3D `SubViewport` is then forced to the exact target size, with the container set to
  no stretch, so the viewport renders at 2560x1440 or 3840x2160 even on the 1920x1080 desktop. The
  size read back from the renderer is stored in each JSON file under `viewport`.
- The camera cuts through six fixed poses with no transition:
  1. `approach` (Walkthrough, golden hour)
  2. `kitchen` (Walkthrough, golden hour)
  3. `living` (Walkthrough, golden hour)
  4. `deck` (Walkthrough, golden hour)
  5. `cutaway` (Build View, cutaway camera, section plane on)
  6. `build_overview_framing` (Build View, framing stage isolated)
- Each pose settles for 0.9 s, then frame times are recorded for 1.8 s. Frame times are wall-clock
  deltas between rendered frames. About 2160 frames are measured per pose hold at 1080p; faster
  frames fill the window, slower frames measure fewer.
- VSync is disabled for the benchmark process, so frame times are not capped to the display
  refresh rate.
- `fps_avg` is measured frames divided by measured seconds. `frame_ms_avg`, `p50`, `p95`, `p99` and
  `max` are taken over the recorded frame deltas of the whole run. `vram_mb` is the video memory
  figure Godot reports for its own resources.
- Lighting is Golden Hour for every run. MSAA follows the preset: Edit = off, Showcase = 2x,
  Capture = 4x. FXAA and debanding are on for all presets (project settings).
- Scene content per report: 1209 meshes, 132 trees, no missing assets.

Run it yourself:

```bash
DISPLAY=:0 scripts/profile.sh
```

## Results

All nine runs were recorded on 2026-12-20 between 04:38 and 04:41 (machine local time). One run per
preset and size.

| Preset | Render size | MSAA | Avg FPS | Frame avg (ms) | p50 (ms) | p95 (ms) | p99 (ms) | Max (ms) | VRAM (MB) | Frames | Draw calls (last pose) |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Edit | 1920x1080 | off | 335.95 | 2.977 | 2.916 | 4.401 | 4.586 | 7.197 | 694.1 | 2160 | 305 |
| Edit | 2560x1440 | off | 224.39 | 4.456 | 4.437 | 6.898 | 7.036 | 11.270 | 759.3 | 1990 | 305 |
| Edit | 3840x2160 | off | 125.32 | 7.980 | 8.619 | 13.773 | 15.296 | 15.713 | 941.6 | 1266 | 305 |
| Showcase | 1920x1080 | 2x | 274.68 | 3.641 | 3.717 | 4.839 | 5.014 | 8.706 | 829.7 | 2160 | 390 |
| Showcase | 2560x1440 | 2x | 183.49 | 5.450 | 5.662 | 7.592 | 7.722 | 10.732 | 984.6 | 1810 | 390 |
| Showcase | 3840x2160 | 2x | 50.34 | 19.866 | 10.962 | 34.224 | 43.572 | 44.644 | 1415.5 | 539 | 390 |
| Capture | 1920x1080 | 4x | 260.17 | 3.844 | 3.936 | 5.094 | 5.269 | 7.641 | 893.5 | 2160 | 390 |
| Capture | 2560x1440 | 4x | 172.63 | 5.793 | 6.066 | 8.034 | 8.323 | 9.746 | 1101.5 | 1721 | 390 |
| Capture | 3840x2160 | 4x | 96.04 | 10.413 | 11.647 | 16.054 | 16.577 | 17.725 | 1686.5 | 1034 | 390 |

Source files: `docs/perf/perf-{edit,showcase,capture}-{1920x1080,2560x1440,3840x2160}.json`.
Per-run logs: `docs/perf/logs/`.

### Per-pose detail, Showcase at 1920x1080

From `pose_reports` in `docs/perf/perf-showcase-1920x1080.json`:

| Pose | Workspace | Avg FPS | Frame avg (ms) | p95 (ms) | Draw calls | Primitives |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| approach | walkthrough | 291.98 | 3.425 | 3.731 | 2565 | 266,791 |
| kitchen | walkthrough | 215.28 | 4.645 | 4.835 | 3142 | 292,335 |
| living | walkthrough | 211.08 | 4.738 | 4.997 | 2898 | 283,945 |
| deck | walkthrough | 266.14 | 3.757 | 4.003 | 2847 | 276,847 |
| cutaway | build | 272.22 | 3.673 | 3.897 | 2895 | 279,591 |
| build_overview_framing | build | 622.86 | 1.605 | 1.775 | 390 | 7,322 |

In that run the pooled `fps_avg` was 274.68 with 2160 frames (360 per pose).

## What these numbers mean

- The interior and exterior views cost the most (about 2,800 to 3,100 draw calls per frame). The
  isolated framing overview is much cheaper (390 draw calls).
- At 1080p on this GPU every preset stays far above 60 FPS. At 4K, Capture stays above 90 FPS,
  Showcase averages about 50 FPS, and Edit averages about 125 FPS.
- VRAM use grows with render size: about 0.7 GB (Edit, 1080p) up to about 1.7 GB (Capture, 4K).

## Limits of these measurements

- **Offscreen, larger than the window.** The 2560x1440 and 3840x2160 runs render into a viewport
  larger than the 1920x1080 desktop (`rendered_offscreen_larger_than_window: true`). On a native 4K
  display the compositor and window also cost time, so on-screen 4K FPS can be lower than these
  figures. The benchmark measures the app's renderer, not desktop compositing.
- **Vsync off.** Real use on a 60 Hz screen is capped at the refresh rate. These frame times show
  headroom, not what you see on screen.
- **One run per combination.** There is no repeated-run average, no confidence interval, and GPU
  clocks were not locked. A single earlier 1080p Showcase run gave 274.38 FPS avg, 3.645 ms avg,
  3.694 ms p50, 4.946 ms p95, 5.13 ms p99 and 829.7 MB VRAM, which is close to the table above.
  Runs vary. One table row also shows this: Showcase at 4K has p50 = 10.96 ms but p95 = 34.22 ms
  and avg = 19.87 ms, so some frames in that run were much slower than the median.
- **The frame-time spread includes pose cuts.** Instant camera cuts between poses (and the
  rebuilding or visibility changes they trigger) fall inside the measured window and raise p95,
  p99 and max.
- **VRAM is Godot's own figure** for the resources it tracks, not the total process or board
  memory.
- **One GPU.** Do not expect the same numbers on other GPUs, drivers, desktop sizes or on
  Wayland. Only this machine and this driver were measured.
- **No claim about real projects.** Only the built-in Woodland Cabin project (7 walls, 14 openings,
  48 furniture items, 1209 meshes) was measured. A larger project is not covered by these numbers.
