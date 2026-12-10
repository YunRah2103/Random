# Nightwatch V10 — Emergency Services Career

## Run
Download `Nightwatch-Boroughs-V10.html` and open it in a modern browser. It is self-contained, including embedded V9 recordings. No build step, external libraries, API keys or network connection are required. New voice lines use the browser's speech synthesis where available. Keep the original V9 file unchanged.

## Controls and progression
Start a single career with £50,000 and three owned responders. Police patrol automatically; medical and fire units stand by. Explore with one-finger pan, pinch, double tap and zoom buttons; tap units, focus them via Fleet, or hold and drag a unit to an established incident. Open Dispatch to answer calls, confirm location, request suitable vehicles, request mutual aid, and inspect the tactical field view. Department allows purchasing and naming units, creating/editing squads, training crews, servicing/upgrading vehicles and adding station capacity. Career shows objectives, trust, funding, history, district expansion, local save/export/import and settings. Time speeds 1x/2x/4x/pause.

## Implementation
- Single persistent career with 8 levels, shift budgets, recovery grants and 9 expandable districts.
- 6,000 x 6,000 world units (36 million square units vs V9's 4.104 million, approximately 8.77x larger theoretical area); 654 road nodes, 1,084 road edges. District density and terrain vary. Road graph is deterministic.
- 50 base scenarios (30 retained from V9, 20 added) with scenario-specific questions, location locks, delayed tracing, multi-service slots, ETA recommendations, field reports, escalation, mutual aid, ambulance transport and handover.
- Custom unit names/call signs, automatic crew assignment, training, condition/fuel/readiness, persistent statistics; squad membership, leader, role, policies, active/standby and dispatch.
- Procedural district tile cache, service-coded unit symbols, parked-unit separation, routes, weather/day-night tint, continuous civilian road traffic with basic lane spacing, signal stops and yielding.
- Main game systems are independent functions within one HTML file. V9 is preserved.

## Verification
Final game source compiled successfully. `node nightwatch/test-v10.cjs` reproduces 25 core checks. All 25 passed against the final HTML, including a simulated hour of quiet operations, save roundtrip, purchase, squad membership, timed tracing, location locking, busy-unit rejection, simultaneous incident resolution, transport, funding and district expansion.

Five DOM/canvas stand-in smoke tests (360x640, 360x780, 390x844, 412x915 and 780x360) passed: title, fleet, purchase, squad creation/edit, career view, incoming-call banner, location verification, field panel, mutual aid and continue career. These were JavaScript integration simulations, NOT visual or real-browser viewport tests. Audio playback, actual gestures, CSS layout, native-device FPS, storage policies and haptics remain unverified.

## Scope and known limitations
This is a functional V10 core release, not the complete commercial-quality implementation of all 38 requirements. District art is procedural and roads use variations of connected grids; the visual scene camera is a simplified state-driven tactical illustration. No detailed pedestrian/train/public event simulation, full collision avoidance or intersection physics, realistic 3D vehicle models, individual recruit/train schedules, free-placement station construction, specialist-specific equipment gates, custom waypoint routes, unit retirement or timeline replay yet. Service compatibility is branch-based; specialists have different unlocks, prices, crews and speeds but most incidents do not enforce specialist capability. Traffic does not dynamically modify the emergency road-graph travel estimate beyond weather and road closures. Advanced caller personality, voice variety and radio audio are limited. Squad policy is applied to member units; standby squads can still have individually available members. Economy and escalation need extended human playtesting. The full requested 23-step journey was tested in component and mocked interface checks, not manually end-to-end on an actual phone. No frame-rate claims are made.

## Recommended next work
Open on a real Samsung S25 or mobile browser, validate gesture handling, screen layouts, long-session performance, field-camera presentation and gameplay pacing. Then improve district identity, realistic scene animation, true specialist capabilities, richer civilian simulation and balancing. Keep this branch separate from the V9 baseline until the owner approves merging.
