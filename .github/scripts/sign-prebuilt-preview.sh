#!/bin/bash
# Turn an unsigned Preview xcarchive from PR validation into the signed
# archive the classic path would have produced, so the unchanged export step
# (xcodebuild -exportArchive) can run on it. Stamps the allocated build number
# and signs with the distribution identity, the installed profile and the
# Preview entitlements, the same inputs Xcode uses when it archives.
# Usage: sign-prebuilt-preview.sh ARCHIVE BUILD_NUMBER TEAM_ID IDENTITY PROFILE_PATH
set -euo pipefail
archive="$1"; build_number="$2"; team_id="$3"; identity="$4"; profile="$5"
repo_root="$(cd "$(dirname "$0")/../.." && pwd)"

app="$(find "${archive}/Products/Applications" -maxdepth 1 -name '*.app' | head -n 1)"
test -d "${app}"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT

/usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${build_number}" "${app}/Info.plist"
/usr/libexec/PlistBuddy -c "Set :ApplicationProperties:CFBundleVersion ${build_number}" "${archive}/Info.plist"
bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "${app}/Info.plist")"
# A signed archive records its team; an unsigned one does not.
/usr/libexec/PlistBuddy -c "Delete :ApplicationProperties:Team" "${archive}/Info.plist" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :ApplicationProperties:Team string ${team_id}" "${archive}/Info.plist"

ent="${work}/entitlements.plist"
cp "${repo_root}/OpenFoodJournal/OpenFoodJournal-Preview.entitlements" "${ent}"
/usr/libexec/PlistBuddy -c "Add :application-identifier string ${team_id}.${bundle_id}" "${ent}"
/usr/libexec/PlistBuddy -c "Add :com.apple.developer.team-identifier string ${team_id}" "${ent}"
/usr/libexec/PlistBuddy -c "Add :get-task-allow bool false" "${ent}"

cp "${profile}" "${app}/embedded.mobileprovision"
find "${app}" -mindepth 1 \( -name '*.framework' -o -name '*.dylib' -o -name '*.appex' \) -print0 |
  while IFS= read -r -d '' nested; do
    codesign --force --sign "${identity}" --timestamp=none "${nested}"
  done
codesign --force --sign "${identity}" --timestamp=none --entitlements "${ent}" --generate-entitlement-der "${app}"
codesign --verify --strict "${app}"
echo "Signed prebuilt ${bundle_id} build ${build_number}."
