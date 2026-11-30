#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/../.."
mkdir -p "${RUNNER_TEMP:?}"
bash .github/scripts/verify-xcode.sh
bash .github/scripts/test-release-workflow.sh
bash .github/scripts/test-debug-isolation.sh
bash .github/scripts/ci-xcodebuild.sh -scheme OpenFoodJournal -destination generic/platform=iOS build-for-testing
bash .github/scripts/ci-xcodebuild.sh -scheme OpenFoodJournal -configuration Preview -destination generic/platform=iOS build
echo OFJ_DEVICE_CONTRACTS_AND_BUILDS_PASSED
