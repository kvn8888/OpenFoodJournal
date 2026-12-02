#!/bin/bash
# Pick the requested simulator (creating it if the image lacks one), start
# booting it in the background and export TASK_SIMULATOR_ID.
set -euo pipefail
device="${TASK_DEVICE:?}"
sdk="$(xcrun --sdk iphonesimulator --show-sdk-version)"
runtime="com.apple.CoreSimulator.SimRuntime.iOS-${sdk//./-}"
id="$(xcrun simctl list devices available --json |
  jq -r --arg runtime "$runtime" --arg name "$device" \
    '[.devices[$runtime][]? | select(.name == $name)][0].udid // empty')"
if [[ -z "$id" ]]; then
  type="$(xcrun simctl list devicetypes --json |
    jq -r --arg name "$device" '[.devicetypes[] | select(.name == $name)][0].identifier // empty')"
  [[ -n "$type" ]] || { echo "No simulator type named $device." >&2; exit 1; }
  id="$(xcrun simctl create "OFJ Agent Task" "$type" "$runtime")"
fi
echo "Selected $device ($id) on $runtime."
echo "TASK_SIMULATOR_ID=$id" >> "${GITHUB_ENV:?}"
xcrun simctl boot "$id" || true
