#!/usr/bin/env bash
set -euo pipefail
stage="${2:-}"
dir="${RUNNER_TEMP}/signal112-v06-overhaul"
mkdir -p "$dir"
case "$1" in
agent)
  if [ -f "$dir/stop" ]; then echo "Skipping $stage: model limit reached."; exit 0; fi
  git rev-parse HEAD > "$dir/base-$stage"
  cat docs/OVERNIGHT-MISSION.md > "$dir/prompt-$stage"
  printf '\nCURRENT STAGE: %s\n%s\n' "$stage" "${STAGE_TASK:?}" >> "$dir/prompt-$stage"
  cat >> "$dir/prompt-$stage" <<'EOF'
Run on Linux GitHub Actions. Godot is installed and xvfb-run is available. Keep changes local; do not git commit/push or edit workflow files. Use free model only for every subagent. Do not inspect credentials. Read prior progress and source first. Limit scope to the stage, integrate code, run tests and actual interaction checks. Write an honest short progress report in docs. Save visual evidence in docs/shots where practical. Stop with the best working version rather than waiting for unlimited resources.
EOF
  set +e
  timeout --signal=TERM --kill-after=20s 28m opencode --standalone run --auto --model opencode/subq-savant-1.4-free "$(cat "$dir/prompt-$stage")" 2>&1 | tee "$dir/agent-$stage.log"
  rc=${PIPESTATUS[0]}
  set -e
  echo "$rc" > "$dir/rc-$stage"
  if [ "$rc" != 0 ] && tail -n 60 "$dir/agent-$stage.log" | grep -Eiq 'rate.?limit|quota exceeded|daily (request )?limit|too many requests|HTTP 429|status.?code.?429|insufficient credits'; then
    touch "$dir/stop"
  fi
  echo "Agent stage $stage exited $rc; checkpoint will independently validate changes."
  ;;
checkpoint)
  [ -f "$dir/base-$stage" ] || exit 0
  base="$(cat "$dir/base-$stage")"
  git reset --mixed "$base"
  # Only game source and documentation may enter a checkpoint. CI and Nightwatch stay unchanged.
  for p in scripts scenes data audio assets art resources shaders theme ui tests tools docs project.godot export_presets.cfg; do
    if [ -e "$p" ] || git ls-files -- "$p" | grep -q .; then git add -A -- "$p"; fi
  done
  git restore --staged --worktree -- docs/OVERNIGHT-MISSION.md
  git restore --worktree -- .
  git clean -fd
  if git diff --cached --quiet; then
    echo "$stage: no game changes" >> "$GITHUB_STEP_SUMMARY"
    exit 0
  fi
  git diff --cached --binary > "$dir/candidate-$stage.patch"
  valid=true
  timeout 180s godot --headless --path . --import > "$dir/import-$stage.log" 2>&1 || valid=false
  timeout 180s godot --headless --path . -s tests/run_tests.gd > "$dir/tests-$stage.log" 2>&1 || valid=false
  timeout 90s godot --headless --path . --quit-after 120 -- --autostart > "$dir/boot-$stage.log" 2>&1 || valid=false
  if grep -Eq 'SCRIPT ERROR|Parse Error' "$dir/import-$stage.log" "$dir/tests-$stage.log" || grep -Eq 'SCRIPT ERROR|Parse Error|ERROR:' "$dir/boot-$stage.log"; then valid=false; fi
  if ! grep -Eq 'Tests: [1-9][0-9]* passed, 0 failed' "$dir/tests-$stage.log"; then valid=false; fi
  if [ "$valid" = true ]; then
    git config user.name "signal112-overnight"
    git config user.email "signal112-v06-overhaul@users.noreply.github.com"
    git commit -m "SIGNAL 112 V0.6: $stage (verified)"
    auth="$(printf 'x-access-token:%s' "$GH_TOKEN" | base64 -w0)"
    git -c "http.https://github.com/.extraheader=AUTHORIZATION: basic $auth" push origin HEAD:refs/heads/signal112-v06-overhaul
    printf '%s: verified checkpoint %s\n' "$stage" "$(git rev-parse --short HEAD)" >> "$GITHUB_STEP_SUMMARY"
  else
    git reset --hard "$base"
    git clean -fd
    rm -rf .godot
    echo "$stage: rejected by independent tests; reverted to last verified checkpoint. Candidate patch retained in diagnostic artifact." >> "$GITHUB_STEP_SUMMARY"
  fi
  ;;
*) exit 2;;
esac
