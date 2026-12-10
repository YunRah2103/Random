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

- [ ] Dispatch flow from incident list / map click, unit selection and multi-unit incidents
- [ ] Police tactics: pursuit, arrest, search, roadblock, cordon, specialist units
- [ ] Fire tactics: spreading fire, rescue, water management, equipment
- [ ] Ambulance: triage, treatment, hospital transport, capacity
- [ ] Personnel: individual crew, skills, equipment, fatigue and rest
- [ ] Incident evolution driven by player decisions and response time
- [ ] Budgets, recruitment, equipment shop and training
- [ ] Career shifts, sandbox and difficulty settings

## Milestone 3 - Content and polish

- [ ] 30+ incident types, several cities, day/night lighting
- [ ] Animated vehicles, emergency lights, traffic and weather
- [ ] Interactive call dialogue with voice-over text styling and branching outcomes
- [ ] Save slots and autosave, pause menu, settings (audio, controls, touch scaling)
- [ ] Tutorial / first shift onboarding

## Milestone 4 - Performance and hardening

- [ ] Spatial partitioning for units/incidents, cached routing metrics
- [ ] Worker-thread pathfinding with a safe main-thread queue
- [ ] 60 FPS budget on desktop, memory budget, map LOD tests
- [ ] Integration tests for the full loop, export smoke tests on all three platforms
- [ ] Playtest checklist and balance pass
