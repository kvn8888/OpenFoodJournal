#!/bin/bash
# Temporary Assistant native menu comparison (see docs/assistant-preview-experiments.md).
# Dispatch: agent-task.yml with task=assistant-native-menu, build=none.
set -euo pipefail
xcodebuild -project OpenFoodJournal.xcodeproj -scheme OpenFoodJournalScreenshots \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "$RUNNER_TEMP/AssistantMenuDerivedData" \
  ARCHS=arm64 CODE_SIGNING_ALLOWED=NO build-for-testing
python3 .github/scripts/test-assistant-native-menu-recording.py
status=0
python3 .github/scripts/record-assistant-native-menus.py || status=$?
cp -R "$RUNNER_TEMP/assistant-native-menu/." "$TASK_OUTPUT/" 2>/dev/null || true
exit "$status"
