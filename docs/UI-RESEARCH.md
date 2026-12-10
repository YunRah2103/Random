# UI research brief - matching 112 Operator's quality

Owner verdict from playtest: graphics poor, map ugly, UI tiny, gameplay boring, mobile controls
barely work. Performance is good and must be preserved.

Researched sources (web): 112 Operator operation guides, store descriptions, game database entries
and player reviews. Key findings:

## What the reference does well

- **Map is the main workspace**, centred, with units/incidents drawn on it in real time.
- **Top bar** holds funds, date/time and pause/speed controls.
- **Unit dispatch panel on the right**: pick a unit card, then the incident on the map (or drag the
  card onto the incident).
- **Tactical / OnSite view** after arrival: command the units on scene with a clear situation view.
- Campaign with an objectives system, emails and a story.
- Day/night, weather, seasons and traffic affect incidents and duty.

## What players criticise (avoid these)

- Cumbersome, menu-heavy UI with too many clicks; interface overwhelming in hectic moments.
- Steep learning curve for newcomers.
- Repetitive calls and a repetitive loop over time.
- Mobile port being fiddly on small screens; heavy CPU on large maps.

## Rules SIGNAL 112 follows

### Map
- Map-first: panels float over it; the centre is never permanently covered.
- Dark cartographic base, strict road hierarchy with casing, buildings with subtle hue variation,
  district labels with a halo that stay readable at every zoom.
- Never let UI cover more than ~45% of the map on desktop, ~55% on phones.

### Desktop command centre (>= 1100 px)
- Compact top bar: clock, budget, reputation, shift goal, contextual hint, speed, HQ / Saves / Career.
- Left column: incident queue. Right column: units, dispatch, tactical.
- Modals (HQ, Career, Saves, dialogue) open over the map with a close action.

### Mobile (first-class, < 720 px)
- Phones are rendered at ~480 logical px of width (content scale factor) so 14-16 px text and
  44-56 px targets stay physically readable - not a shrunken desktop.
- Bottom tray with large tabs: Calls, Units, Dispatch, Tactical, More (HQ / Saves / Career).
- Touch cluster on the map: zoom in/out, centre, pause, dispatch.
- Tap selects the nearest call/unit; drag pans; pinch zooms; long press is supported.

### Feedback for every action
- Toast for every meaningful event (incoming call, dispatch, resolution with reward).
- Contextual hint line that always says what to do next.
- Colour plus label for severity, never colour alone.

### Gameplay pacing
- First call quickly after start; the generator paces spawns with the difficulty.
- A visible shift goal and end-of-shift payoff.
- Dispatch in two steps: select call -> dispatch unit.

## Acceptance checklist

- [x] Desktop screenshot readable without zooming.
- [x] Mobile 480x900: large tray tabs, 56 px rows, readable text.
- [ ] Complete a full shift session by hand.
- [x] 60 FPS retained on desktop (batched map meshes, 78 FPS measured).
