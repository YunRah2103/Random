# Performance

How the simulation performs, how to measure it, and where the time goes.

## Running the benchmark

`tools/benchmark_sim.gd` is a headless harness that stresses the whole simulation
layer: a large synthetic city, a heavy incident load, continuous unit dispatch and
3000 ticks of `sim.tick(0.1)`.

```bash
godot --headless --path . -s tools/benchmark_sim.gd
```

- Run it from the project root (after `godot --headless --path . --import` has
  registered the `class_name` scripts).
- It exits with code `0` when the run completes and `1` only if the world cannot
  be built (for example an empty road network).
- Everything is seeded and deterministic: city seed `11`, simulation seed `112`,
  cache probe seed `9`. Incident placement and unit routing are identical on
  every run; only the timings vary between machines.
- It takes a few seconds on a desktop machine. Run it three times and compare
  the median if you are chasing a small regression.

What the harness does:

1. Builds `CityMapData.generate_synthetic(11, Vector2(3000, 3000))` - a 3000 x 3000 m
   grid city (16 x 16 graph nodes, ~480 road edges, a few hundred buildings).
2. Creates a `Simulation` on `nightmare` difficulty and starts it.
3. Seeds 48 incidents straight from `sim.generator` into `sim.incidents` and sets
   `sim.spawn_multiplier` to `8`, so new calls keep arriving during the run.
4. Every 10 ticks (a quarter of a game minute) dispatches the nearest available units to the
   most dangerous open incidents, capped at 16 evaluated incidents per pass.
5. Times every `sim.tick(0.1)` with `Time.get_ticks_usec()` and collects the samples.
6. Probes the road-network path cache with 64 repeated `shortest_path()` queries on
   a cold cache, then reports the cache size reached during the run.
7. Measures `OS.get_static_memory_usage()` before the city, after setup and after
   the run.

`sim.tick(0.1)` advances the clock by `0.1 s * 0.25 game minutes/s = 0.025` game
minutes, so 3000 ticks cover 75 game minutes at 1x speed. A real 60 FPS frame
passes about 0.0167 s, so this is a deliberately heavier per-tick workload than
a normal frame.

## Reading the output

| Row | Meaning |
| --- | --- |
| City generation | Time to build the synthetic city data. |
| Simulation setup | `Simulation.setup()` (road graph, stations, units, generator) plus incident seeding. |
| Seeded incidents | Incidents inserted before the measured run. |
| Total tick time | Sum of all 3000 `sim.tick()` samples. |
| Total run (tick loop) | Wall time of the whole loop, including dispatch passes. |
| Benchmark wall time | Wall time of the script from city generation to the report. |
| Average ms/tick | Mean of the per-tick samples. The headline number. |
| p50 / p95 / p99 ms/tick | Nearest-rank percentiles of the sorted samples (`ceil(fraction * n) - 1`). p95 shows the worst 5% of ticks, which is what players feel as stutter. |
| Max ms/tick | Slowest single tick. Normally an outlier (A* miss, many incidents closing at once). |
| Throughput | Ticks per wall-second of the loop. |
| Dispatch overhead | Time spent in dispatch passes. Not part of the tick samples, but part of the loop. |
| Dispatch assignment | Successful unit assignments / dispatch attempts. |
| Peak incidents | Largest number of live incidents at any point. |
| Spawned during run | Incidents created by the simulation's own spawner. |
| Closed during run | Incidents removed, split into resolved and failed. |
| Open incidents at end | `sim.incidents.size()` after the last tick. |
| Units busy at end | Units not idle / total units. |
| Path cache probe | 64 path queries run twice on a cold cache. The second pass should be almost all hits; the first pass shows how often duplicate queries already hit. |
| Path cache peak | Peak cache occupancy observed / `RoadNetwork.MAX_CACHE_ENTRIES` (512). A saturated cache means evictions during the run. |
| Memory before / after setup / after run | `OS.get_static_memory_usage()` at three points. |
| Memory delta | After the run minus before. |
| RESULT | Overall verdict against the budgets below. |

Status values: `PASS` is within the desktop budget, `WARN` is over the desktop
budget but within the Android budget, `FAIL` is over the Android or memory budget.

## Performance budgets

| Target | Budget | Notes |
| --- | --- | --- |
| 60 FPS desktop frame | 16.6 ms | Whole frame: simulation, rendering, UI, physics. |
| Simulation, desktop | <= 4 ms/tick | Leaves ~12 ms for rendering, UI and physics and keeps headroom for spikes. |
| Simulation, Android | <= 8 ms/tick | Mobile CPUs are several times slower; 8 ms still fits a 60 FPS frame on mid-range devices. |
| Memory | <= 250 MB | Static engine + game memory, measured with `OS.get_static_memory_usage()`. |

The benchmark applies the per-tick budget to both the average and p95 tick
times. A good run passes on both; a run that only passes on the average has
stutter spikes worth investigating.

## Latest results

Fill this in after running `tools/benchmark_sim.gd` (`godot --headless --path . -s tools/benchmark_sim.gd`).

| Date | Platform | Avg ms/tick | p95 ms/tick | Peak incidents | Memory | Result |
| --- | --- | --- | --- | --- | --- | --- |
| 2026-12-10 | Desktop (Windows, Godot 4.7.2 headless) | 0.224 | 0.440 | 57 | 28.9 MB | PASS |
| _TBD_ | Android | _TBD_ | _TBD_ | _TBD_ | _TBD_ | Not measured yet - needs a device or emulator |

<!-- LEAD: run tools/benchmark_sim.gd and copy the rows from its output table. -->

## Known hot spots

1. **A\* pathfinding** - `RoadNetwork.shortest_path()` keeps the open list as a
   plain array and scans it linearly (and calls `open.has()` per neighbour), so
   each query is roughly O(n^2). Dispatch scoring runs one query per candidate
   unit and service, which multiplies the cost.
2. **Dispatch scoring** - `DispatchEngine.nearest_available()` calls
   `_travel_score()` for every unit, and `_travel_score()` does two
   `nearest_node()` lookups plus a full A* query. `suggest_for_incident()`
   repeats that per service and again for extra units.
3. **Unit movement bookkeeping** - `Unit._advance()` and
   `Simulation._unit_path_complete()` recompute `RoadNetwork.path_length()` over
   the whole path every tick, and `path_position()` rescans the path from its start.
4. **Incident tick** - `Simulation._tick_incidents()` emits a signal per incident
   per tick and `_units_on_scene()` scans assigned units; `Incident.available_actions()`
   allocates and sorts dictionaries on every call.
5. **Map drawing** - `MapRenderer` redraws roads, buildings and district labels;
   it culls to the visible rect, but the GL Compatibility renderer still pays per
   draw call. This is rendering time, outside the simulation budget.
6. **Traffic system** - `TrafficSystem.update()` runs congestion and weather
   smoothing every tick; cheap today, but it grows with the road-class table.

## Planned optimisations

1. **Spatial index for dispatch** - use the existing `SpatialIndex` to shortlist
   units near an incident instead of A*-scoring every unit.
2. **Path cache** - the LRU cache (`MAX_CACHE_ENTRIES = 512`) already avoids
   repeat queries. Plan: cache path length alongside the path, raise the cap,
   and make the probe in the benchmark track evictions.
3. **Worker threads** - batch A* queries and per-incident updates onto
   `WorkerThreadPool`, with a single-threaded fallback for the Web export.
4. **A\* priority queue** - replace the linear open-list scan with a binary heap.
5. **Cache path length per unit** - compute it once in `assign_path()` and reuse
   it in `_advance()` / `_unit_path_complete()`.
6. **Coalesce incident updates** - mark incidents dirty and emit one update per
   tick instead of one signal per incident.
