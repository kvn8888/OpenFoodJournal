#!/bin/bash
# Decide whether an App Store promotion can reuse testflight's validation.
#
# Every OFJ Preview UAT release (preview/*) is published only after Cloud CI
# passed for its tree. If the newest Preview tag reachable from HEAD has the same
# app, Xcode project and test files as HEAD, the promotion PR and the app-store
# push would re-run the same suite on the same code, so they reuse it instead.
set -euo pipefail

reused=false
tag=""
reason="Full validation: no Preview UAT build with identical app and test files."
if [[ "${DISABLE_REUSE:-}" == "true" ]]; then
  reason="Full validation: reuse disabled by DISABLE_APP_STORE_VALIDATION_REUSE."
else
  prefix="$(jq -r '.preview.tagPrefix' ci/release-config.json)"
  tag="$(git tag --merged HEAD --list "${prefix}*" --sort=-creatordate | head -n 1)"
  if [[ -n "${tag}" ]]; then
    dir="$(mktemp -d)"
    if gh release download "${tag}" --pattern release-manifest.json --dir "${dir}" >/dev/null 2>&1 &&
       bash .github/scripts/verify-promotion.sh --kind preview-uat "${tag}" "${dir}/release-manifest.json" >/dev/null &&
       git diff --quiet "${tag}" HEAD -- OpenFoodJournalTests OpenFoodJournalUITests; then
      reused=true
      reason="Reused validation of Preview UAT \`${tag}\`: app, Xcode project and tests are identical."
    else
      reason="Full validation: app or test files differ from Preview UAT \`${tag}\`, or its manifest did not verify."
    fi
  fi
fi

echo "${reason}"
if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then echo "${reason}" >> "${GITHUB_STEP_SUMMARY}"; fi
printf 'reused=%s\npreview_tag=%s\n' "${reused}" "${tag}" >> "${GITHUB_OUTPUT:?}"
