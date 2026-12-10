# Cloud development workflow

This repository is set up so Godot 4 development, testing, exports and the OpenCode
coding agent all run in GitHub Actions. Nothing here needs Godot, the Android SDK or
OpenCode installed on a local machine.

## What runs in the cloud

| Workflow | File | Trigger | What it does |
| --- | --- | --- | --- |
| Godot CI | `.github/workflows/godot-ci.yml` | push to `main`, pull requests, manual | Imports the project, runs unit tests, boots the main scene, then exports **Windows**, **Web** and **Android** builds as downloadable artifacts |
| OpenCode Agent | `.github/workflows/opencode.yml` | manual dispatch, `@opencode` issue comments from the owner/collaborators | Installs the OpenCode CLI, runs the agent on the repo and opens a pull request with its changes |

A reusable composite action (`.github/actions/setup-godot/action.yml`) downloads a pinned
Godot version (currently **4.7.2**) and the matching export templates, and caches them so
later runs are fast.

## Can the free model be authenticated in the cloud?

**Yes - with an OpenCode API key, and it stays $0.** `SubQ Savant 1.4 Free`
(`opencode/subq-savant-1.4-free`) is a free model on OpenCode Console: input, output and
cached tokens are all priced at $0. It is *not* available anonymously, though. A private,
unauthenticated OpenCode server reports `Model unavailable: opencode/subq-savant-1.4-free`,
and the OpenCode docs state that the `opencode` provider is absent when signed out until
an account is connected or `OPENCODE_API_KEY` is set. Once the key is present, the free
model resolves like any other OpenCode model (verified locally through a signed-in server:
the model answered as expected).

To authenticate it in GitHub Actions:

1. Sign in at <https://opencode.ai/console> (free account).
2. Create an API key: **Account -> Personal API keys -> Add API key** (a **service account**
   key under **Settings -> Service accounts** is a better fit for CI, since its usage is not
   tied to you).
3. In GitHub: **Settings -> Secrets and variables -> Actions -> New repository secret**,
   name it `OPENCODE_API_KEY`, and paste the key. The workflow reads it via
   `${{ secrets.OPENCODE_API_KEY }}`.

No billing details or credits are required for the free model, and the GitHub Actions
minutes for this public repository are free. Keep in mind that the free model has its own
daily request limit and is offered "for a limited time" - if a run is rate-limited or the
model disappears, set the `OPENCODE_MODEL` repository variable to another
`opencode/...` model your key can use.

## One-time GitHub setup

1. Add the `OPENCODE_API_KEY` secret (above).
2. Optional: add a repository variable `OPENCODE_MODEL` to override the default model.
3. Push the changes to `main`. The Godot CI workflow starts on its own.
4. Optional: in **Settings -> Actions -> General**, make sure workflows are enabled for
   the repository.

## Using the OpenCode agent

- **Manual:** *Actions -> OpenCode Agent -> Run workflow*, type a task, and run it.
  The agent edits the checkout and the workflow opens a PR for the result.
- **From an issue or PR:** comment `@opencode <task>` as the repository owner or a
  collaborator. The workflow runs and replies on the issue with the PR link.

The agent never pushes to `main` and the workflow's `opencode.json` denies `git push` and
`gh pr merge` inside the agent session. Only the workflow itself pushes a branch and opens
the PR. Comment-triggered runs are restricted to `OWNER`, `MEMBER` and `COLLABORATOR`
author associations because the agent has access to the API key.

## Godot CI details

- **Tests:** `tests/run_tests.gd` is a dependency-free headless runner. Every
  `tests/test_*.gd` file exposes `test_*` methods that return `""` on success or a failure
  message. Add tests next to new game logic.
- **Boot check:** the main scene runs for five frames headless, catching broken scenes or
  `_ready()` errors.
- **Windows:** release export to `build/windows/Random.exe` (embedded PCK).
- **Web:** release export to `build/web/index.html`.
- **Android:** debug APK to `build/android/Random.apk`, using JDK 17, the Android SDK
  (platform 35, build-tools 35.0.1) and an auto-generated debug keystore. For a Play Store
  release, create a real keystore and add `GODOT_ANDROID_KEYSTORE_RELEASE_PATH`,
  `GODOT_ANDROID_KEYSTORE_RELEASE_USER` and `GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD` as
  secrets, switch the export mode to release and the Android preset to an AAB.
- Artifacts are kept for 14 days and can be downloaded from each workflow run page.

## Cost and requirements

- GitHub Actions on a public repository: **$0**.
- Godot, export templates, Android SDK: free and installed only inside the runner.
- The OpenCode model: **$0** (free tier, rate-limited).
- No local game development software is required.

## Verifying locally

You can reproduce the CI checks on any machine that has a Godot 4.7 binary (for example a
portable download - no installation):

```bash
godot --headless --path . --import
godot --headless --path . -s tests/run_tests.gd
godot --headless --path . --quit-after 5
godot --headless --path . --export-release "Windows Desktop" build/windows/Random.exe
godot --headless --path . --export-release "Web" build/web/index.html
```

The Android export additionally needs JDK 17 and the Android SDK, which the CI workflow
installs automatically.

## Troubleshooting

- **`Model unavailable` in the agent workflow:** the `OPENCODE_API_KEY` secret is missing,
  invalid or does not have access to that model. Check the secret, then the
  `OPENCODE_MODEL` variable.
- **Godot download fails:** GitHub release URLs are pinned to `GODOT_VERSION`; check that
  the version exists at <https://github.com/godotengine/godot/releases>.
- **Android export fails:** confirm the SDK packages installed (`platforms;android-35`,
  `build-tools;35.0.1`) and that `editor_settings-4.tres` points at
  `$ANDROID_SDK_ROOT` and `$JAVA_HOME`.
- **Export preset errors:** run the import step first; Godot needs `.godot/` populated
  before exporting.
