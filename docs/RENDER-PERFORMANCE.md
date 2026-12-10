# Render performance

How the game performs when it actually draws frames, how to measure it, and where the rendering time goes.

This is the rendering counterpart of [PERFORMANCE.md](PERFORMANCE.md): the simulation benchmark
(`tools/benchmark_sim.gd`) times `sim.tick()` headlessly, while `tools/render_benchmark.gd` times real
frames drawn by the game scene on a GPU.

## Running the benchmark

```bash
godot --path . -s tools/render_benchmark.gd -- --autostart
```

- **Windowed only.** The tool refuses to run with `--headless` and exits with code `1`, because a
  headless run never draws a frame (see below).
- `--autostart` is passed after `--`, so the game shell receives it as a user argument, skips the main
  menu and starts a shift by itself. Without it the benchmark still runs, but it measures the menu
  instead of a live shift.
- Run it from the project root after `godot --headless --path . --import` has registered the
  `class_name` scripts.
- Exit code `0` means PASS, `1` means FAIL (or the scene could not be loaded, or too few samples were
  collected).

The harness:

1. Loads `scenes/main.tscn`, instantiates it and adds it to the root in `_initialize()`.
2. Warms up for 120 frames - about 2 seconds at 60 FPS - counted in frames rather than seconds, so
   shader compilation, font glyph caching and the first redraws are always skipped no matter how long
   they take.
3. Records the `delta` of every following frame in an `Array[float]` until 8 seconds of frame time have
   accumulated (about 480 frames at 60 FPS).
4. Prints frames sampled, average FPS, average/p50/p95/p99/max frame milliseconds, and the CPU, GPU,
   renderer, window size and static memory.
5. Applies the 60 FPS budget to **both** the average and the p95 frame time: PASS requires both to be
   `<= 16.67 ms` and at least 60 samples.

## What the tool measures

`tools/render_benchmark.gd` measures the wall-clock time between frames of the real game scene -
simulation, map drawing, unit and traffic markers, weather, UI and GPU submission together, exactly as
a player experiences it. The per-frame `delta` values are the complete frame cost; their mean gives the
average FPS and their sorted percentiles show stutter:

| Metric | Meaning |
| --- | --- |
| Frames sampled | Number of recorded frame deltas. Fewer than 60 makes the percentiles unreliable and fails the run. |
| Average FPS | Frames / total sampled seconds. The headline number. |
| Average frame | Mean frame time in milliseconds. |
| p50 frame | Median frame: the typical frame. |
| p95 frame | Worst 5% of frames - what players feel as stutter. |
| p99 / max frame | Outliers: shader compilation, spawn spikes, a hitch from the OS. |
| Memory | `OS.get_static_memory_usage()` at report time. |
| CPU / GPU / Renderer / Window | `OS.get_processor_name()`, the video adapter name, the active rendering method and the window size, so a result can be attributed to a machine. |

## Why headless runs are invalid for rendering FPS

`--headless` makes Godot use the dummy display and rendering drivers. No window is created, no GPU
commands are issued, `_draw()` output is discarded and vsync does not exist. The frame loop then runs
as fast as the CPU can go and the numbers say nothing about the renderer - a headless "FPS" can be
thousands of frames per second on a machine that renders the city at 20 FPS.

That is why `tools/benchmark_sim.gd` is deliberately headless (it times `sim.tick()`, not pixels) and
this benchmark is deliberately not. CI can run the simulation benchmark anywhere; the render benchmark
needs a GPU, a window and a display, so run it on the target desktop (and on the Android device itself,
not an emulator without a GPU).

## The 60 FPS budget

| Target | Budget | Notes |
| --- | --- | --- |
| Frame | 16.67 ms | 1000 / 60. Whole frame: simulation, rendering, UI and physics. |
| Average frame | <= 16.67 ms | Required for PASS. |
| p95 frame | <= 16.67 ms | Required for PASS. Worst 5% of frames - stutter. |
| p99 / max frame | informational | Outliers show hitches worth investigating. |
| Memory | <= 250 MB | `OS.get_static_memory_usage()`, shared with the simulation benchmark budget. |

A run that only passes on the average has stutter spikes worth investigating. With vsync enabled (the
default) the measured frame time is capped at the display refresh rate, so a 60 Hz display measures
exactly the target; use a high-refresh display or disable vsync to see headroom.

## Results

| Date | Platform | Renderer | Avg FPS | Avg ms | p95 ms | Memory | Result |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 2026-12-10 | Desktop (Windows, Ryzen 5 5500 / RX 9060 XT) | GL Compatibility | 78.4 | 12.75 | 13.33 | 59.8 MB | PASS - 60 FPS target met |
| _TBD_ | Android | GL Compatibility | _TBD_ | _TBD_ | _TBD_ | _TBD_ | Not measured yet - needs a device |

Fill these in from the benchmark output (`Frames sampled`, `Average FPS`, `Average frame`, `p95 frame`,
`Memory`, `RESULT`).

## Known rendering hot spots

| Hot spot | Where | Why it costs |
| --- | --- | --- |
| Map `_draw` | `MapRenderer._draw()` | Every visible road is filled, and at normal quality major roads also get a casing pass (all roads at high quality), as one `draw_polyline` per road - plus buildings and district labels. Redraws whenever the camera view rect changes. |
| Building count | `MapRenderer._draw_buildings()` | One `draw_colored_polygon` per visible building, plus an outline polyline at high quality. Real OSM extracts have thousands of buildings, so draw calls scale with the city. |
| Unit markers | `UnitLayer._draw()` | The layer redraws every frame because the siren animation advances. Each unit costs several canvas commands (two halo circles, body, arc, rect, heading line, optional selected ring and two text draws for the label). |
| Traffic dots | `TrafficVisuals._draw()` | Redraws every frame with up to 400 dots at high quality. Each dot calls `sample_polyline()`, which walks the road polyline, and `_sync_vehicles()` scans every road each frame. |
| Weather | `WeatherLayer._draw()`, `DayNightLayer._draw()` | Rain particles and fog haze are drawn per frame, and at night the tint rectangle plus up to 250 lamp glows (four circles each) are redrawn. |
| UI redraw | `scripts/main.gd` panels | Incident and unit panels are rebuilt on every simulation signal and the HUD clock updates every frame while the shift runs, so a busy dispatch tick causes many control relayouts. |

## Planned optimisations

**Already in place** - spatial culling in the renderer: `MapRenderer` culls roads against cached
per-polyline bounds and buildings through a `SpatialIndex`, `UnitLayer` and `TrafficVisuals` cull against
the camera's visible world rect, district labels skip off-screen centres, and traffic, day/night and
weather have per-quality draw caps.

1. **View culling** - cull road polylines per segment instead of per whole road, put roads in a spatial
   index like buildings, and skip label layout entirely when the district centre is off-screen.
2. **LOD by zoom** - drop road casing and minor road classes when zoomed out, draw building outlines
   only at high zoom, scale traffic dots and weather particles by zoom/quality, and keep unit labels
   behind their existing zoom threshold.
3. **Batching** - merge roads of one class into a single canvas item (or a `MultiMesh`), and use
   `MultiMesh`/merged geometry for buildings, unit markers and traffic dots to cut draw calls.
4. **Incremental traffic** - cache each dot's polyline sample and advance it along the road instead of
   re-walking the polyline every frame; rebuild vehicle counts only when congestion changes.
5. **UI coalescing** - mark panels dirty on simulation signals and refresh at most once per frame,
   updating labels in place instead of rebuilding rows.
