#!/bin/bash
# Experimental (exp-turbo): turn an unsigned Preview .app built during PR
# validation into a signed IPA with a newly allocated build number, without
# recompiling. Mirrors what `xcodebuild -exportArchive` does for a single-target
# app with no extensions or embedded frameworks that need their own profiles.
#
# Usage: resign-preview.sh APP_DIR BUILD_NUMBER OUT_IPA
# Env:   OFJ_SIGN_IDENTITY   codesign identity; "-" (ad-hoc) for dry runs
#        OFJ_PROFILE_PATH    provisioning profile to embed (optional for dry runs)
#        OFJ_TEAM_ID         team ID for application-identifier
set -euo pipefail

app_src="$1"
build_number="$2"
out_ipa="$3"
identity="${OFJ_SIGN_IDENTITY:--}"
team_id="${OFJ_TEAM_ID:?}"
repo_root="$(cd "$(dirname "$0")/../../.." && pwd)"

work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
mkdir -p "${work}/Payload"
cp -R "${app_src}" "${work}/Payload/"
app="${work}/Payload/$(basename "${app_src}")"

# 1. Stamp the build number that App Store Connect allocated for this deploy.
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${build_number}" "${app}/Info.plist"
bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "${app}/Info.plist")"

# 2. Resolve entitlements: the checked-in Preview file plus the identifiers the
#    signing step normally injects. With a real profile, aps-environment and
#    get-task-allow follow the profile (production push, no debugger).
ent="${work}/entitlements.plist"
cp "${repo_root}/OpenFoodJournal/OpenFoodJournal-Preview.entitlements" "${ent}"
/usr/libexec/PlistBuddy -c "Add :application-identifier string ${team_id}.${bundle_id}" "${ent}"
/usr/libexec/PlistBuddy -c "Add :com.apple.developer.team-identifier string ${team_id}" "${ent}"
/usr/libexec/PlistBuddy -c "Add :get-task-allow bool false" "${ent}"
if [[ -n "${OFJ_PROFILE_PATH:-}" ]]; then
  cp "${OFJ_PROFILE_PATH}" "${app}/embedded.mobileprovision"
  security cms -D -i "${OFJ_PROFILE_PATH}" > "${work}/profile.plist"
  aps="$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:aps-environment' "${work}/profile.plist" 2>/dev/null || echo production)"
  /usr/libexec/PlistBuddy -c "Set :aps-environment ${aps}" "${ent}"
else
  /usr/libexec/PlistBuddy -c "Set :aps-environment production" "${ent}"
fi

# 3. Sign nested code first, then the app.
find "${app}" -mindepth 1 \( -name '*.framework' -o -name '*.dylib' -o -name '*.appex' \) -print0 |
  while IFS= read -r -d '' nested; do
    codesign --force --sign "${identity}" --timestamp=none "${nested}"
  done
codesign --force --sign "${identity}" --timestamp=none --entitlements "${ent}" --generate-entitlement-der "${app}"
codesign --verify --strict "${app}"

# 4. Package.
rm -f "${out_ipa}"
(cd "${work}" && /usr/bin/ditto -c -k --sequesterRsrc --keepParent Payload "${out_ipa}")
echo "Signed ${bundle_id} build ${build_number} with identity '${identity}' -> ${out_ipa}"
