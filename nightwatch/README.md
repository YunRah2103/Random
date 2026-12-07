# Nightwatch — Boroughs of Meridian (V9)

## Starting point
`Nightwatch-Boroughs-V9.html` is the original self-contained playable mobile browser game, including embedded synthetic voice audio. Open it directly in a modern browser or serve this directory locally. No build or dependencies are required for this baseline.

## Agent handover
Develop an original, commercial-quality emergency dispatch simulator inspired by 911 Operator. Do not copy its proprietary assets or branding. Preserve the V9 baseline and use separate commits/branches for major changes.

Priorities from the owner:
- A clean, map-first phone UI with polished transitions, minimal overlays and distinct vehicle icons.
- A much larger, visually diverse living city with small moving vehicles, visible pedestrians, road-following traffic, reliable pinch zoom, swipe panning and drag-to-dispatch.
- Distinct, personalised emergency calls with varied voices, useful scenario-specific questions, and no dispatch until the location is confirmed by the caller or a sufficiently delayed trace.
- A shift briefing and active patrols before calls arrive; unpredictable events, specialist units, pursuits, scene decisions, hospital transfers, progression and meaningful fleet management.
- Animated emergency vehicles and live on-scene activity rather than static illustrations.
- Target smooth performance on Samsung Galaxy S25 in portrait and landscape. Test touch controls, location locks, response completion, audio and frame rate; report actual test results.
- Eventually package an installable Android APK; Google Play release is a separate task requiring developer credentials, signing and store review.

## Status
V9 is a browser prototype, not a finished commercial game or native Android release. The HTML is the source of truth. The Android source archive is not included in this repository at this stage. Keep documentation and setup instructions current as development progresses.

## V11 — Incident Command (nightwatch-v11 branch)
Open `Nightwatch-Boroughs-V11.html` directly in a modern browser. V9 and V10 are unchanged. V11 retains the V10 save schema and reads the previous local save as a fallback; subsequent saves use a separate V11 key. Career JSON import/export remains available.

New features: field-command choices (rapid resolution or thorough assessment with a £350 quality bonus), automatic decision timeout, live incident deadlines and sorted call queue, pre-call shift briefings, caller replay, pedestrians, distinct emergency vehicles, hospital-route retry and incident-command career statistics.

QA: JavaScript compilation and nine deterministic engine assertions passed, covering new saves, location lock, verified dispatch, arrival at field command, manual decisions, medical transport with bonus, save roundtrip, automatic decisions and false-alarm closure. Browser interaction, audio playback and Galaxy S25 frame rate have not been independently tested.
