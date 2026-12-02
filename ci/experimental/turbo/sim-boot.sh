#!/bin/bash
# Experimental (exp-turbo): create and boot one simulator per appearance in
# the background while the job restores or builds products. Writes
# "<appearance>=<udid>" lines to $1 when both are ready, and timings to $2.
set -euo pipefail
ready_file="$1"
timing_file="$2"
device_type_name="${3:-iPhone 17 Pro}"
start=$(date +%s)
stamp() { echo "$1=$(( $(date +%s) - start ))" >> "${timing_file}"; }

sdk="$(xcrun --sdk iphonesimulator --show-sdk-version)"
runtime="com.apple.CoreSimulator.SimRuntime.iOS-${sdk//./-}"
type_id="$(xcrun simctl list devicetypes -j | jq -er --arg n "${device_type_name}" \
  '[.devicetypes[] | select(.name == $n or (.name | startswith($n)))] | sort_by(.name) | last | .identifier')"

udids=()
for appearance in light dark; do
  udid="$(xcrun simctl create "OFJ Turbo ${appearance}" "${type_id}" "${runtime}")"
  udids+=("${udid}")
  xcrun simctl boot "${udid}"
done
stamp boot_requested
for udid in "${udids[@]}"; do xcrun simctl bootstatus "${udid}" -b > /dev/null & done
wait
stamp booted

i=0
for appearance in light dark; do
  udid="${udids[$i]}"; i=$((i + 1))
  xcrun simctl status_bar "${udid}" override --time 9:41 --dataNetwork wifi --wifiMode active \
    --wifiBars 3 --batteryState charged --batteryLevel 100
  xcrun simctl ui "${udid}" appearance "${appearance}"
  echo "${appearance}=${udid}" >> "${ready_file}.tmp"
done
stamp ready
mv "${ready_file}.tmp" "${ready_file}"
