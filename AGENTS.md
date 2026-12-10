# AGENTS.md

Instructions for AI coding agents working in this repository.

## What this repository is

- A **Godot 4.7** game project (GDScript, GL Compatibility renderer) at the repository root.
- `nightwatch/` and `README.md` are pre-existing handover material. **Do not modify or delete them** unless a task explicitly asks for it.
- Target platforms: **Windows**, **Android** and **Web**. Keep the project exportable to all three (avoid platform-only APIs without a fallback).

## Layout

| Path | Purpose |
| --- | --- |
| `project.godot` | Godot project settings |
| `scenes/` | Scenes (entry point: `scenes/main.tscn`) |
| `scripts/` | GDScript. Pure logic belongs in `scripts/game_state.gd`-style classes |
| `tests/` | Headless unit tests (`test_*.gd`) and the runner (`run_tests.gd`) |
| `export_presets.cfg` | Windows / Android / Web export presets |
| `.github/workflows/` | Cloud CI (Godot builds + OpenCode agent) |
| `docs/CLOUD-WORKFLOW.md` | How the cloud setup works and what must be configured |

## Commands

Godot may not be installed on the machine; CI always has it. If `godot` is available:

```bash
# Import assets / register class_name scripts
godot --headless --path . --import

# Run the unit tests (exit code 1 on failure)
godot --headless --path . -s tests/run_tests.gd

# Boot the main scene for a few frames
godot --headless --path . --quit-after 5

# Exports
godot --headless --path . --export-release "Windows Desktop" build/windows/Random.exe
godot --headless --path . --export-release "Web" build/web/index.html
godot --headless --path . --export-debug "Android" build/android/Random.apk
```

## Conventions

- GDScript style: tabs for indentation, `snake_case` functions/variables, `PascalCase` classes, typed signatures where practical.
- Add a unit test in `tests/` for every piece of game logic you add. Tests are plain `RefCounted` classes with `test_*` methods; a test returns `""` on success or a failure message.
- Never commit secrets, keystores, `build/` output or the `.godot/` cache.
- Keep changes small and focused; the cloud agent opens a pull request instead of pushing to `main`.
- The default model is `opencode/subq-savant-1.4-free` (free, but rate-limited). Do not change the model unless asked.
