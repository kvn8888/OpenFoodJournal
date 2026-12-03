#!/usr/bin/env bash
set -euo pipefail
scope="$(cd "$(dirname "$0")" && pwd)/app-change-scope.sh"
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
cd "$fixture"
git init -q
git config user.name "CI fixture"
git config user.email "ci@example.invalid"
mkdir -p .agents/skills .github/workflows OpenFoodJournal OpenFoodJournalTests
touch OpenFoodJournal/App.swift
git add .
git commit -qm base
initial=$(git rev-parse HEAD)

check() {
  local event=$1 base=$2 app=$3 validate=$4 actual expected
  : > "$fixture/result"
  GITHUB_EVENT_NAME="$event" BEFORE_SHA="$base" GITHUB_OUTPUT="$fixture/result" bash "$scope"
  actual=$(cat "$fixture/result")
  expected=$(printf 'app_changed=%s\nvalidate=%s' "$app" "$validate")
  [[ "$actual" == "$expected" ]] || { echo "Expected $expected, got $actual" >&2; exit 1; }
}
touch .agents/skills/guide .github/workflows/check.yml
git add .agents .github
git commit -qm cleanup
check push "$initial" false false
check pull_request '' false false
check workflow_dispatch '' true true
check push 0000000000000000000000000000000000000000 true true
mkdir -p .github/scripts
touch .github/scripts/generate-screenshots.py .github/workflows/screenshots.yml
git add .github
git commit -qm 'screenshot tooling'
check pull_request '' false false
mkdir -p ci/tasks
touch ci/tasks/capture.sh .github/scripts/agent-task-simulator.sh .github/workflows/agent-task.yml
git add ci .github
git commit -qm 'agent task'
check pull_request '' false false
touch .github/workflows/cloud-ci.yml
git add .github
git commit -qm 'validation workflow'
check pull_request '' false true
touch .github/scripts/ci-xcodebuild.sh
git add .github
git commit -qm 'validation script'
check pull_request '' false true
mkdir -p ci_scripts
touch ci_scripts/ci_post_clone.sh
git add ci_scripts
git commit -qm 'xcode cloud script'
check pull_request '' false true
check push "$initial" false true
touch OpenFoodJournalTests/Example.swift
git add OpenFoodJournalTests
git commit -qm tests
check push "$initial" false true
check pull_request '' false true
git mv OpenFoodJournal/App.swift Archived.swift
git commit -qm 'move file out of app'
check push "$initial" true true
git commit -q --allow-empty -m 'trailing cleanup'
check push "$initial" true true
mkdir -p OpenFoodJournal.xcodeproj
touch OpenFoodJournal.xcodeproj/project.pbxproj
git add OpenFoodJournal.xcodeproj
git commit -qm 'change project'
check pull_request '' true true
if GITHUB_EVENT_NAME=push BEFORE_SHA=invalid GITHUB_OUTPUT="$fixture/result" bash "$scope" 2>/dev/null; then
  echo 'Unexpected successful comparison against a missing base' >&2
  exit 1
fi
