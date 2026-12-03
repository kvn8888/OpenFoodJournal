#!/bin/bash
# Fixture checks for verify-external-testflight.sh: production RC (schema 3) and
# historical (schema 2) builds pass; Preview UAT manifests and mismatches fail.
set -euo pipefail
verifier="$(cd "$(dirname "$0")" && pwd)/verify-external-testflight.sh"
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
cd "$fixture"
git init -q
git config user.name "CI fixture"
git config user.email "ci@example.invalid"
mkdir ci
cat > ci/release-config.json <<'JSON'
{"appStoreAppID":"100","testFlightGroupID":"internal","externalTestFlightGroupID":"external",
 "testFlightTagPrefix":"testflight/","releaseCandidateTagPrefix":"release-rc/"}
JSON
git add . && git commit -qm base
sha=$(git rev-parse HEAD)
git tag release-rc/1.6-14
git tag testflight/1.5-9
git tag preview/1.6-10
manifest() { # schema kind app build version
  jq -n --argjson s "$1" --arg k "$2" --arg app "$3" --arg b "$4" --arg v "$5" --arg c "$sha" \
    '{schemaVersion:$s, manifestKind:$k, appStoreAppID:$app, buildID:"bid", buildNumber:$b, version:$v,
      ipaSHA256:"x", commitSHA:$c, whatToTest:"notes", releaseNotes:{requiresHumanApproval:true}}' > m.json
}
pass() { bash "$verifier" "$1" m.json >/dev/null || { echo "Expected $1 to pass" >&2; exit 1; }; }
fail() { if bash "$verifier" "$1" m.json >/dev/null 2>&1; then echo "Expected $1 to fail" >&2; exit 1; fi; }
manifest 3 production-rc 100 14 1.6; pass release-rc/1.6-14
fail testflight/1.6-14
manifest 2 "" 100 9 1.5; pass testflight/1.5-9
manifest 3 preview-uat 200 10 1.6; fail preview/1.6-10
manifest 3 production-rc 999 14 1.6; fail release-rc/1.6-14
manifest 3 production-rc 100 15 1.6; fail release-rc/1.6-14
echo "External TestFlight verifier fixtures passed."
