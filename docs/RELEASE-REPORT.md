# Release gate - progress report

Stage: **release** (final quality gate). Base: `3e8aa47` plus the verified
overnight checkpoints (`audit-mobile`, `touch-loop`, `map-art`, `gameplay`,
`playtest`, `refine`, `integration`). Changes are local to this checkout - no
commit, push or workflow edit was made by the agent.

Environment: GitHub Actions Linux runner (AMD EPYC 7763, 4 CPUs), Godot
**4.7.2**, Xvfb, Mesa **llvmpipe** software rasteriser. **No physical Android
device and no GPU were available.**

## What this gate found and fixed

The release gate started by re-running the real-input interaction suite, which
had been reported green earlier. It failed 6 of 125 checks, and two of them
were a genuine product bug rather than test drift:

- **Touch cluster off-screen (release blocker).** `TouchControls._ready()` used
  `set_anchors_preset(PRESET_FULL_RECT)`. Because the node was already in the
  tree, that call kept its current zero-size rect and wrote offsets of
  `-1280, -2399`; the cluster ended up at negative coordinates with every
  button (zoom, centre, pause, DISPATCH) outside the viewport. Taps could never
  reach them. Fixed with `set_anchors_and_offsets_preset`, so the cluster fills
  the viewport. A widget regression test now asserts the cluster fills its
  parent and stays inside the viewport above the tray margin.
- **Save load left the player on the More tab.** After loading, the Calls tab
  is now focused so the restored calls are immediately selectable.
- **Two test-flow bugs** were corrected: the portrait pass clicked a Call row
  while the More tab was open, and checked Tactical actions while the More tab
  was still current. Both now open the tab they drive; nothing was skipped.

## Verification

```bash
godot --headless --path . -s tests/run_tests.gd
xvfb-run -a godot --path . -s tools/interaction_test.gd
godot --headless --path . --quit-after 5
```

- **Unit suite: 383 passed, 0 failed** (382 before this gate plus the new touch
  cluster regression test). No test was disabled.
- **Interaction suite: 129 checks, 0 failures** across **480x900**, **900x480**
  and **1280x720**. It drives the real scene with pointer events and, on the
  map, real `InputEventScreenTouch`/`InputEventScreenDrag` events: tutorial
  action gates, call selection, caller dialogue, dispatch, arrival, tactical
  actions, touch pause, save/load, pause, back navigation, volume and shift
  completion/next shift.
- **Boot smoke test**: the main scene runs 5 frames headless without errors.
- **Exports** (written to `/tmp/opencode/export`, outside the repo):
  Web `index.html`, Windows Desktop `Random.exe` and Android debug `Random.apk`
  all exported successfully. No credential values were read or printed (the
  export logs print a harmless "cannot connect to daemon at tcp:5037" because
  no device is attached).

## Performance

Measured on the same Linux runner; no GPU.

- Simulation benchmark (heavy nightmare load): **0.323 ms/tick average,
  p95 0.436 ms, p99 0.537 ms, max 1.747 ms, 2981 ticks/s, 31.2 MB peak.**
  **PASS** against the 4 ms desktop budget.
- Windowed rendering benchmark at 1280x720 on Mesa llvmpipe: **18.7 FPS
  average, 53.47 ms average frame, p95 54.55 ms, p99 58.33 ms.** **FAIL**
  against 60 FPS, but this is a software rasteriser. No hardware GPU or phone
  FPS was measured, so real-device frame rate remains unknown.

## Visual evidence

`docs/shots/release/` contains 24 freshly rendered frames (menu, tutorial,
start, call, dispatch, unit, tactical, shift) at **480x900**, **900x480** and
**1280x720**, produced by `tools/capture_shots.gd` under Xvfb.

Honest limitation: the frames were verified as valid PNGs at the expected
dimensions with thousands of distinct colours and non-flat brightness
statistics, but **this agent cannot perceive image content in this
environment**, so aesthetic visual acceptance is not claimed. Layout (tab fit,
HUD fit, tray/cluster overlap, control bounds) is instead verified numerically
by the interaction suite. A human should look at the shots on real hardware.

## Limitations and remaining work

- No physical Android device: touch is exercised through synthetic touch and
  pointer events, not finger accuracy on glass.
- No GPU: rendering was measured under llvmpipe only; phone/desktop FPS is
  unknown.
- CI audio runs on the dummy driver; sound cues are logic-tested, not heard.
- The shift summary is still a Tactical card rather than a dedicated campaign
  screen; sandbox settings and a full settings menu remain in the backlog.
- The world save snapshot version is unchanged (`version` 1); older saves
  still load through the additive restore path.
- Nightwatch, README, workflows, export presets, credentials and previous
  builds were not modified.
