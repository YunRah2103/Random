# Development backlog - SIGNAL 112

Living backlog. `[x]` done, `[~]` in progress, `[ ]` pending. The lead updates it every run.

## Milestone 1 - Foundation (this run)

- [x] Architecture contracts and module ownership (`docs/ARCHITECTURE.md`)
- [x] `GameClock` (speed, pause, day/time formatting)
- [x] `CityMapData` (bundled OSM extract format + synthetic fallback)
- [x] `RoadNetwork` (graph build, nearest-node grid, cached A*)
- [x] OSM city pipeline and detailed map rendering (map agent)
- [x] Incident catalog, branching calls and evolution (incidents agent)
- [x] Units, stations and dispatch engine (units agent)
- [x] Dark UI widgets and responsive layout (ui agent)
- [x] Economy, saves, career and difficulty (meta agent)
- [x] `Simulation` integration and playable main scene (lead)
- [x] Full test suite green, Windows/Android/Web exports verified
- [x] Browser preview of the milestone build (Web export served locally)
- [x] PR opened with this milestone

## Milestone 2 - Core gameplay loop

- [x] Dispatch flow from incident list, unit selection, multi-unit dispatch of the required services
- [x] Police tactics: search, pursuit, arrest, roadblock, cordon (gated by units on scene + cooldowns)
- [x] Fire tactics: water line with water supply, hydrant refill, rescue, ventilation
- [x] Ambulance: triage, stabilise, hospital transport with hospital capacity and bed recovery
- [x] Incident evolution driven by player actions (danger, progress, flags, casualties)
- [x] Traffic and weather affecting unit speed (hour-of-day congestion, rain/fog/storm)
- [x] Animated unit markers with pulsing emergency lights on the map
- [x] Animated road traffic dots scaled by congestion
- [x] Day/night map tint and street lights driven by the clock
- [x] Individual crew members with skill, equipment, fatigue and XP feeding tactical effectiveness
- [x] Specialist unit catalog (SWAT, K9, helicopter, ladder, hazmat, critical care) with station purchase API and tactical bonuses
- [x] Start menu for career/sandbox and difficulty selection, gated shift start
- [x] Spatial index wired into map building culling
- [x] Career/sandbox mode module wired into simulation setup (starting money, spawn multiplier, shift goals)
- [x] Spatial index in dispatch/unit queries - renderer integration done
- [x] Patrol assignment for idle units with auto-dispatch to nearby calls
- [x] Headquarters screen: recruitment, equipment shop, training and specialist purchases
- [x] Save-slot menu (save/load/delete) wired to SaveService
- [~] Career shift UI details (XP, rank, unlocks) - rank/XP exist in the backend, no dedicated screen yet
- [ ] Sandbox settings UI beyond the start menu
- [ ] Specialist purchase shop UI per station from the map (HQ covers it)
- [ ] Individual crew differentiation (per-member fatigue and skills beyond the unit average)

## Milestone 3 - Content and polish

- [ ] 30+ incident types, more cities, day/night lighting
- [ ] Animated vehicles on roads (not just markers), traffic jams and weather visuals
- [ ] Interactive call dialogue with branching outcomes wired into every panel
- [ ] Save slots and autosave, pause menu, settings (audio, controls, touch scaling)
- [x] Tutorial / first shift onboarding - action-gated tour verified end-to-end (select, dispatch, tactical)

## Overnight quality overhaul - touch loop (this run)

- [x] Phone-first shell verified at 480x900 and 900x480 (bottom tray in portrait, right tray in landscape)
- [x] Compact two-column map touch cluster that never covers the tray or HUD in either orientation
- [x] Single-row landscape HUD so the tray regains 48 px
- [x] Incident markers on the map: severity fill, stage ring, pulse and the selected call's title
- [x] Incoming/selected calls centre the map so the list and the map stay connected
- [x] Call-loop feedback: Calls tab count, arrival hand-off, persistent resolution/reward card with NEXT CALL
- [x] One-tap ALL in Dispatch; ticked units now enable the floating DISPATCH button
- [x] Mixed dispatch selection skips units taken by another call instead of failing the whole batch
- [x] Tutorial suspends while a caller dialogue needs the space, then resumes
- [x] Back/Escape closes the dialogue and overlays before the app exits
- [x] Real touch-event tests on the map (tap selects, drag pans without selecting) plus pointer-driven widget tests in both orientations
- [x] Tactical actions sorted with enabled actions first
- [ ] Physical Android device playtest - no device in this environment; touch is exercised with synthetic InputEventScreenTouch events
- [x] Cartography contrast and park/water/road labels - rebuilt in the map-art pass (see below)
- [ ] Audio volume/settings UI
- [ ] Full shift end summary and career screen


## Overnight quality overhaul - map art (this run)

- [x] Bundled water, park and river geometry for Berlin and London (136/117 areas plus the Spree and Thames centrelines) via `tools/enrich_city_areas.py`; the pipeline supports the new optional JSON layers
- [x] Cartographic hierarchy rebuild: cohesive dark palette, per-class road casing/fill/centre lines, park and water fills with outlines, building palette
- [x] Readable labels: rotated road names with plates, park/water/river names, district labels with a boundary ring instead of a flat area wash
- [x] Original top-down vehicle artwork per service (police car, fire truck, ambulance) with service palettes, cabins, stripes and flashing light bars; heading follows the unit's path
- [x] Incident effects: per-kind glyphs, expanding ping ring, stage ring, severity fill and a selected-call title plate
- [x] Dispatch routes: animated dashed route layer with arrowhead, target ring, service colours and view culling
- [x] Map layers wired into the main scene in draw order (ground, parks, water, buildings, roads, day/night, traffic, weather, routes, incidents, units)
- [x] Adaptive map quality: software rasterisers (llvmpipe, SwiftShader, ...) get normal quality to protect frame time; GPUs keep full detail
- [x] Multi-zoom map evidence tool (`tools/capture_map_shots.gd`) and screenshots in `docs/shots/map-art`
- [x] Unit, interaction and export checks re-run after integration
- [ ] Physical Android device playtest - still no device in this environment
- [ ] Moving vehicle sprites on every road (traffic is still animated dots)
- [ ] Landmark icons for stations/hospitals and map layer toggles
- [ ] Per-label collision packing beyond the current spacing heuristic


## Overnight quality overhaul - gameplay (this run)

- [x] Call dialogue flags now change incident danger/progress (capped, once per flag) with a visible summary
- [x] Tactical danger/control meters, stage, on-scene services and a persistent consequence line
- [x] Multi-service `Coordinate services` action and a coordination cash bonus on resolution
- [x] Reward breakdown (`base/speed/safety/coordination/score`) and reputation delta carried in the report
- [x] `RECALL` manual order for en-route/on-scene units
- [x] Open-call queue cap for pacing instead of unbounded call pile-up
- [x] Shift goals progress on resolved calls, earnings and saved casualties; shift summary card with `NEXT SHIFT`
- [x] Six new procedural audio cues and a 100/50/mute master volume control
- [x] Tactical/dispatch lists no longer rebuild under a finger; tactical list no longer auto-scrolls away from the live action
- [x] Result card scrolls so `NEXT` stays reachable in a short landscape tray
- [x] 381 unit tests and 73 real-input interaction checks green; Web/Windows/Android debug exports verified locally
- [ ] Physical Android device playtest - still unavailable in this environment
- [ ] GPU/phone FPS measurement - render benchmark here is llvmpipe software only
- [ ] Dedicated campaign/shift-end screen - current summary is a Tactical card
- [ ] Per-goal HUD detail beyond the first unfinished goal and overall ratio


## Overnight quality overhaul - integration (this run)

- [x] Desktop side columns rebuilt as real layout containers: Calls + Dispatch on the left, Units + Tactical on the right; the dispatch unit list now has usable height instead of a clipped strip
- [x] One action set on every platform: Headquarters, Saves, Career, Tutorial and Sound are reachable on desktop (HUD) and phone (More tab)
- [x] Tray tab policy now matches the shipped shell (`More`, not a phantom `HQ` tab)
- [x] More tab is scrollable, so the volume control and secondary screens never clip on a short landscape tray
- [x] Tutorial now guides the real UI: a start-shift gate, automatic Calls/Dispatch/Tactical tab focus per action, budget/district context, and replay from GUIDE or the More tab
- [x] Tutorial card no longer blocks map taps (only its buttons take input)
- [x] Interaction suite gained a full 1280x720 desktop pass plus tab-width and HUD-fit assertions (103 checks)
- [x] 382 unit tests green; Web, Windows and Android debug exports verified locally
- [ ] Dedicated campaign/shift-end screen - the summary is still a Tactical card
- [ ] Sandbox settings UI beyond the start menu
- [ ] Physical Android device playtest - none available in this environment


## Overnight quality overhaul - release gate (this run)

- [x] Fixed a release blocker: the floating touch cluster had zero size (`set_anchors_preset` kept a zero rect and wrote negative offsets), so zoom/centre/pause/DISPATCH were off-screen and untappable. It now fills the viewport via `set_anchors_and_offsets_preset`, with a widget regression test.
- [x] Loading a save now returns the player to the Calls tab so restored calls are immediately selectable.
- [x] Interaction suite corrected to open the Calls/Tactical tabs it drives; it now runs **129 checks, 0 failures** across 480x900, 900x480 and 1280x720.
- [x] **383 unit tests green**; no test disabled.
- [x] Fresh evidence: 24 rendered frames at 480x900, 900x480 and 1280x720 in `docs/shots/release/` (PNG dimensions and non-blank statistics verified programmatically).
- [x] Simulation benchmark PASS: 0.323 ms/tick average, p95 0.436 ms, p99 0.537 ms, max 1.747 ms, 2981 ticks/s, 31.2 MB peak.
- [x] Web, Windows Desktop and Android debug exports verified (written outside the repo).
- [ ] Render benchmark FAIL on Mesa llvmpipe: 18.7 FPS / 53.47 ms average, p95 54.55 ms. Software rasteriser only - no GPU or phone FPS measured.
- [ ] Visual acceptance by a human on real hardware - screenshots exist but this agent cannot perceive image content; layout was verified numerically instead.
- [ ] Physical Android device playtest - still no device in this environment.


## Milestone 4 - Performance and hardening

- [ ] Worker-thread pathfinding with a safe main-thread queue
- [ ] Spatial partitioning wired into map culling and unit queries
- [ ] 60 FPS budget on desktop, memory budget, map LOD tests
- [ ] Export smoke tests on all three platforms (CI does this on every PR)
- [ ] Playtest checklist and balance pass
