# SIGNAL 112 - game design

A dispatcher-style emergency services simulator. The player runs a city's police, fire and ambulance
response from a command centre: they take calls, dispatch units, make tactical decisions on scene and
manage budgets, staffing and reputation across a shift.

## Core loop

1. A call arrives with a branching dialogue (caller mood, uncertain address, missing information).
   Choices set flags that change the incident (severity, required services, hidden hazards).
2. The player dispatches one or more units from the map or the incident panel. Travel time depends on
   the road network, unit speed, fatigue and traffic.
3. On scene the incident evolves: danger rises while unattended, units reduce it and unlock tactical
   actions per service.
4. Resolution quality depends on response time, unit match, crew skill and player choices. Success pays
   money and reputation; failure costs both.
5. Between calls the player manages units (rest, refit, recruit), spends budget and watches the shift goal.

## Services and roles

| Service | Strengths | Tactical actions |
| --- | --- | --- |
| Police | speed, scene control | pursue, arrest, search, roadblock, cordon, specialist units |
| Fire | resilience, rescue | spread control, rescue, water supply, equipment |
| Ambulance | triage, transport | triage, treat, stabilise, transport to hospital |

Crew are individuals with skill, equipment and fatigue. A tired crew works slower; resting restores them.

## Incident evolution

Every incident has `danger`, `severity`, `progress` and `casualties`. Unattended incidents escalate faster;
some spread to nearby buildings or block roads. Player decisions (call dialogue and on-scene tactics) can
lower danger early, change required services, or reveal hidden hazards. Incidents end `resolved` (success),
`failed` (danger 100) or abandoned.

## Content families

Crime, medical, collision, fire, disaster, protest, major emergency. Each family has several scenarios
with its own dialogue trees, services, resolve time and deterioration rate. The catalog is data-driven in
`data/incidents/incidents.json` so content can grow without touching code.

## Economy

- Starting budget by difficulty.
- Hourly income from reputation; upkeep per deployed unit.
- Rewards for resolution, penalties for failure, bonuses for fast response and casualties avoided.
- Purchases: recruitment, equipment, training, stations.

## Modes

- **Career:** a shift with goals, XP, ranks and unlocks.
- **Sandbox:** free play with adjustable spawn rate and unlimited budget.
- **Difficulty:** easy, normal, hard, nightmare modify spawn rate, income, severity and starting money.

## Controls

- **Desktop:** mouse drag/wheel on the map, click incidents and units, keyboard shortcuts (space pause,
  1-4 speed, Esc close dialogue).
- **Touch:** one-finger drag, pinch zoom, 44 px minimum tap targets, bottom tab tray for panels.

## Presentation

Dark command-centre interface, muted map with warm street lighting, coloured service accents, animated
sirens and unit markers, compact typography and a responsive layout that moves panels into a bottom tray on
narrow screens.
