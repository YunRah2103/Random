# SIGNAL 112 overnight quality overhaul

Owner playtest rejected the earlier Android build: bad graphics, ugly map, tiny/nonexistent UI, boring gameplay, and the camera was almost the only working touch interaction. Performance felt good. Latest base is 3e8aa47. The recent scaling fix is promising but has not been physically playtested.

Goal: a beautiful, intuitive, engaging original 112 Operator-inspired game, not a pile of disconnected systems. Start with one excellent city and a complete playable shift. Preserve the working backend, save compatibility where practical, Nightwatch and the previous build. Use free models/assets only. No publishing, purchases, or secrets in source or logs.

## Work stages
1. Reference and design: inspect existing game at 480x900, 900x480, 1280x720. Study actual reference material if reachable. Launch 10 parallel subagents if supported, assigning non-overlapping files: cartography, vehicle art, mobile shell, desktop UI, touch, core gameplay, tactical simulation, sound, onboarding, QA. Use fewer if quota or concurrency demands; report actual results. Establish clear integration contracts and a short prioritised plan. Implement immediately, not merely plan.
2. Mobile-first core loop: prominent incoming call, select incident, choose unit, dispatch, track arrival, meaningful tactical actions, resolution and reward. Make every step accessible by touch, with large hit targets, readable text, safe areas, no clipping, obvious states, back/close navigation, reliable tap vs pan. Add a playable tutorial that requires actual actions. Test portrait and landscape.
3. Map and presentation: rebuild weak rendering/art instead of tiny cosmetic tweaks. Professional readable cartographic hierarchy, park/water/road labels where source data supports them, scalable recognisable vehicles, incidents, routes, selection, traffic and purposeful animations. Original assets, high visual cohesion. Audio feedback, optional volume controls.
4. Engaging simulation: meaningful pacing, varied calls, multi-service coordination, manual orders, clear consequences. Avoid redundant menus and backend-only content. Preserve performance.
5. Integrate and refine: play scripted end-to-end sessions using real UI input, screenshot and inspect both phone orientations and desktop. Use independent QA to find defects; fix severe issues before adding features. Verify saves, pause, touch, dispatch, tactical interactions. Do not claim physical Android testing without a device.
6. Final polish: repeat playtest, repair regressions, tune pacing, profile realistic load, verify all exports. Update backlog with implemented vs unfinished work. Report test count, actual screenshot evidence, interaction tests, performance environment and limitations.

## Acceptance
- Phone UI readable without zooming, common touch targets >=48 logical px, no clipped lists or overlapping controls.
- Incoming call quickly leads to a playable, meaningful dispatch and tactical resolution; player knows what to do without a manual.
- Player can select, dispatch and command units on Android touch and desktop mouse, with clear feedback.
- Screenshots of real rendering at 480x900, 900x480 and 1280x720 where possible. Do not fabricate visual inspection.
- Actual interaction tests, not merely boot or logic tests. Headless timing is not GPU FPS. Target 60 FPS on capable hardware, report actual measured hardware and unknowns.
- Keep all previous tests meaningful; no disabling tests to pass.
- Preserve Nightwatch, README, workflows, credentials, previous builds; do not modify automation or git yourself. The workflow checkpoints verified changes and exports.
- Work autonomously within bounded free-model runtime. If quota is reached or a task is too large, leave an honest checkpoint and avoid repeated retries.
