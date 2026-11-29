#!/bin/bash
set -euo pipefail
[[ "${CI_WORKFLOW:-}" == "OFJ Full Benchmark 20261129" ]] || exit 0
[[ "${CI_XCODEBUILD_ACTION:-}" == "build-for-testing" ]] || exit 0
cd "${CI_PRIMARY_REPOSITORY_PATH:?}"
export RUNNER_TEMP="${CI_DERIVED_DATA_PATH:?}/OFJ-device"
mkdir -p "$RUNNER_TEMP"
time bash .github/scripts/verify-xcode.sh
time bash .github/scripts/test-release-workflow.sh
time bash .github/scripts/test-debug-isolation.sh
time bash .github/scripts/ci-xcodebuild.sh -scheme OpenFoodJournal -destination generic/platform=iOS build-for-testing
time bash .github/scripts/ci-xcodebuild.sh -scheme OpenFoodJournal -configuration Preview -destination generic/platform=iOS build
echo OFJ_DEVICE_CONTRACTS_AND_BUILDS_PASSED
