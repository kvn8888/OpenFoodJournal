#!/usr/bin/env bash
set -euo pipefail

# Use complete Git trees. A push can contain several commits, and a rename
# out of the app or deletion of its last file still changes the shipped tree.
case "$GITHUB_EVENT_NAME" in
  workflow_dispatch)
    printf 'app_changed=true\nvalidate=true\n' >> "$GITHUB_OUTPUT"
    exit 0 ;;
  pull_request) base='HEAD^1' ;;  # First parent of the checked-out PR merge.
  push)
    base=${BEFORE_SHA:?Missing push base}
    if [[ "$base" == 0000000000000000000000000000000000000000 ]]; then
      base=$(git hash-object -w -t tree /dev/null)
    fi ;;
  *) echo "Unexpected event: $GITHUB_EVENT_NAME" >&2; exit 1 ;;
esac

changed() {
  local status=0
  git diff --quiet --no-renames "$base" HEAD -- "$@" || status=$?
  case "$status" in
    0) echo false ;;
    1) echo true ;;
    *) return "$status" ;;
  esac
}

# Same app paths as verify-promotion.sh.
app_changed=$(changed OpenFoodJournal OpenFoodJournal.xcodeproj)
validate=$app_changed
if [[ "$validate" == false ]]; then
  validate=$(changed OpenFoodJournalTests OpenFoodJournalUITests)
fi
# Changes to the validation and release machinery itself still need a macOS
# run on the PR, or a broken CI change would only surface on the next app PR.
# Screenshot, recording, agent-task and docs tooling has its own opt-in workflows.
if [[ "$validate" == false ]]; then
  validate=$(changed ci ci_scripts .github/scripts \
    .github/workflows/cloud-ci.yml .github/workflows/testflight.yml .github/workflows/app-store.yml \
    ':(exclude).github/scripts/generate-screenshots.py' \
    ':(exclude).github/scripts/test-screenshot-export.py' \
    ':(exclude).github/scripts/record-assistant-native-menus.py' \
    ':(exclude).github/scripts/test-assistant-native-menu-recording.py' \
    ':(exclude).github/scripts/agent-task-simulator.sh' \
    ':(exclude)ci/tasks')
fi
printf 'app_changed=%s\nvalidate=%s\n' "$app_changed" "$validate" >> "$GITHUB_OUTPUT"
echo "App or Xcode project changed: $app_changed. App, tests or validation machinery changed: $validate."
