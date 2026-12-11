# Integration stage - progress report

Stage: **integration** (unify mobile/desktop presentation, remove clutter, fix
inconsistent controls, finish player-facing integration, guided tutorial).

Base: `3e8aa47` plus the verified overnight checkpoints (`audit-mobile`,
`touch-loop`, `map-art`, `gameplay`). All changes are local to this checkout -
no commit, push or workflow edit was made by the agent.

Environment: GitHub Actions Linux runner (AMD EPYC 7763, 4 CPUs), Godot
**4.7.2**, Xvfb, Mesa llvmpipe software rasteriser. **No physical Android
device was available.**

## What changed

- **Desktop layout rebuilt** (`scripts/main.gd`). The left "column" was a bare
  `Control`, so the Calls panel never filled it. Both sides are now real
  `VBoxContainer`s: Calls + Dispatch on the left, Units + Tactical on the
  right. The Dispatch panel went from a ~220 px strip with a half-clipped unit
  list to a ~320 px panel whose checkboxes are fully tappable. This was found
  by the new desktop interaction pass, not by guessing.
- **Control parity across platforms**. SOUND and GUIDE now exist in the
  desktop HUD as well as the phone More tab; HQ / SAVES / CAREER keep working
  from both. The pure layout policy (`MobileLayout.tray_tabs`) no longer
  promises an `HQ` tab that the shell does not build - the fifth tab is
  `More`.
- **More tab is scrollable**. Adding the tutorial entry pushed the volume
  control below the fold in landscape; the tab now scrolls, and volume is kept
  first because it is the most used control.
- **Guided tutorial** (`scripts/ui/tutorial_panel.gd`, `scripts/main.gd`):
  - a new action-gated "Start the shift" step teaches the clock before the
    first call;
  - each action step brings the matching tray tab forward (Calls, Dispatch,
    Tactical, Units) through `TutorialPanel.focus_for_action()`;
  - the card shows the current city/district and budget, updates when money
    changes, and no longer blocks taps on the map behind it;
  - the tour is replayable from `GUIDE` (desktop HUD) or `TUTORIAL` (More tab),
    and finishing it shows a toast.
- **Visual evidence refreshed** for every major state at 480x900, 900x480 and
  1280x720 in `docs/shots/integration/`.

## Verification

```bash
godot --headless --path . -s tests/run_tests.gd
xvfb-run -a godot --path . -s tools/interaction_test.gd
godot --headless --path . --quit-after 5
```

- **Unit suite: 382 passed, 0 failed.** One new test covers the tutorial's
  action-to-tab contract; the existing tutorial content test now also requires
  the start-shift gate. No test was disabled.
- **Interaction suite: 103 checks, 0 failures** across **480x900**, **900x480**
  and **1280x720**. It drives the real scene with pointer events and, on the
  map, real `InputEventScreenTouch`/`InputEventScreenDrag` events. The new
  desktop pass covers side-column placement, HUD fit, dispatch-list height,
  mouse-driven call selection, dialogue, unit ticking, dispatch, arrival and a
  tactical action. Phone passes also assert that all five tray tabs fit the tab
  bar and that the tutorial points at the right tab.
- **Boot smoke test**: main scene runs 5 frames headless without errors.
- **Exports**: Web (`index.html`), Windows Desktop (`Random.exe`) and Android
  debug APK all exported successfully to `/tmp/opencode/export`. No credential
  values were read or printed.

## Performance

Measured on the same Linux runner (no GPU).

- Simulation benchmark (heavy nightmare load): **0.300 ms/tick average,
  p95 0.410 ms, p99 0.447 ms, max 1.608 ms**, 3213 ticks/s, 31.2 MB peak.
  **PASS** against the 4 ms desktop budget.
- Windowed rendering benchmark at 1280x720 on Mesa llvmpipe: **18.7 FPS
  average, 53.52 ms average frame, p95 54.55 ms** - a **FAIL** against 60 FPS,
  but this is a software rasteriser, not a phone or desktop GPU. No hardware
  GPU or phone FPS was measured here, so the real-device frame rate remains
  unknown.

## Visual evidence

`docs/shots/integration/` contains 24 real rendered frames (menu, tutorial,
start, call, dispatch, unit, tactical, shift) at **480x900**, **900x480** and
**1280x720**, produced by `tools/capture_shots.gd` under Xvfb. The interaction
suite additionally saves its own frames to `/tmp/opencode/interaction/`.

## Limitations

- No physical Android device: touch is exercised through synthetic touch events
  and pointer input, not finger accuracy on glass.
- Desktop rendering was inspected under Xvfb with llvmpipe; GPU-specific
  rendering and FPS are unknown.
- The shift summary is still a Tactical card, not a dedicated campaign screen;
  sandbox settings and a full settings menu remain in the backlog.
- Nightwatch, README, workflows, export presets and project settings were not
  modified; the save format was not changed.
