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
- [ ] Cartography contrast and park/water/road labels - still a dedicated pass (portrait map reads dim)
- [ ] Audio volume/settings UI
- [ ] Full shift end summary and career screen


## Milestone 4 - Performance and hardening

- [ ] Worker-thread pathfinding with a safe main-thread queue
- [ ] Spatial partitioning wired into map culling and unit queries
- [ ] 60 FPS budget on desktop, memory budget, map LOD tests
- [ ] Export smoke tests on all three platforms (CI does this on every PR)
- [ ] Playtest checklist and balance pass
