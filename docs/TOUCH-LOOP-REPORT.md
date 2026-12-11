# Touch loop rebuild - progress report

Stage: **touch-loop** (phone-first call -> dispatch -> tactical resolution).
Base: `3e8aa47` plus the verified audit commit. No commits were made by the
agent; the workflow checkpoints the working tree.

## What was rebuilt

- **Phone shell and touch policy** (`scripts/ui/mobile_layout.gd`,
  `scripts/ui/touch_controls.gd`, `scripts/main.gd`): the floating map
  controls are now a compact two-column grid on phones, sit above the tray in
  portrait and left of it in landscape, and can never overlap the tray or the
  HUD. A pure `touch_cluster_margins()` policy is unit tested.
- **Landscape HUD** (`scripts/ui/hud.gd`): landscape phones now use the
  single-row HUD instead of the stacked phone bar, returning 48 px to the map
  and tray.
- **Map incidents** (`scripts/map/incident_layer.gd`, `scripts/main.gd`): calls
  are drawn on the map with severity fill, stage ring, pulse and the selected
  call's title. Selecting or receiving a call centres the map on it.
- **Call loop feedback** (`scripts/main.gd`, `scripts/ui/tactical_panel.gd`):
  the Calls tab shows the pending count, the first on-scene arrival hands off
  to Tactical, and a closed call leaves a persistent result card with reward,
  score, response time, casualties and a NEXT CALL button.
- **Dispatch** (`scripts/ui/dispatch_panel.gd`, `scripts/sim/dispatch_engine.gd`,
  `scripts/sim/simulation.gd`): one-tap ALL ticks the suggested units, the
  selection syncs to the floating DISPATCH button, and a unit taken by another
  call no longer makes the whole batch fail.
- **Tutorial and back navigation** (`scripts/ui/tutorial_panel.gd`,
  `scripts/main.gd`): the action-gated tutorial suspends while a caller
  dialogue needs the space; Escape/back closes the dialogue and overlays
  instead of being swallowed by the periodic refresh.
- **Tactical list** (`scripts/ui/tactical_panel.gd`): enabled actions are
  sorted first so a phone player does not have to hunt through unavailable
  service actions.

## Tests and interaction checks

Commands:

```bash
godot --headless --path . -s tests/run_tests.gd
xvfb-run -a godot --path . -s tools/interaction_test.gd
```

- Unit suite: **354 passed, 0 failed** (including new IncidentLayer tests and
  the mobile touch-cluster policy).
- Interaction suite: **61 checks, 0 failures** across 480x900 and 900x480.
  It drives the real scene with synthetic touch events on the map (tap selects,
  drag pans without selecting), pointer events on widgets, the tutorial's
  action gates, the dialogue, dispatch, arrival, tactical action and a real
  call resolution with the reward card.
- Touch events are real `InputEventScreenTouch`/`InputEventScreenDrag` events
  through the viewport input pipeline. Widget touch on a device is Godot's
  touch-to-mouse emulation, which the suite exercises through pointer events.

## Visual evidence

Real rendered frames are in `docs/shots/touch-loop/` at
**480x900**, **900x480** and **1280x720** for menu, tutorial, start, call,
dispatch, unit and tactical states. They were produced by
`tools/capture_shots.gd` under Xvfb; nothing was hand-edited.

## Performance

Environment: GitHub Actions Linux runner, AMD EPYC 7763, no GPU
(Mesa llvmpipe software rasteriser), Godot 4.7.2.

- Simulation benchmark (`tools/benchmark_sim.gd`): **0.438 ms/tick average,
  0.710 ms p95** under a heavy nightmare load (48 seeded incidents, 8x spawn,
  3000 ticks), within the 4 ms desktop budget. Peak memory 31.9 MB.
- Windowed rendering benchmark (`tools/render_benchmark.gd --autostart`):
  **16.1 FPS average, 62.1 ms average frame, 63.9 ms p95** at 1280x720.
  This is a **FAIL against 60 FPS**, but it is measured on a software
  rasteriser, not a phone or desktop GPU, so it is not representative of
  real hardware. It is reported here rather than hidden.

## Limitations

- No physical Android device was available: do not read this as a hardware
  touch test. The synthetic touch tests cover the input path and the layout
  maths, not finger accuracy on glass.
- The portrait map still reads dim and the cartography labels pass is not in
  this stage; a dedicated map/art pass remains.
- Audio volume controls and a full shift-end summary are still pending.
- Save format was not changed; Nightwatch, README and workflow files were not
  touched.
