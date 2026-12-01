#!/bin/bash

set -euo pipefail

: "${APPLE_DISTRIBUTION_CERTIFICATE_B64:?Missing APPLE_DISTRIBUTION_CERTIFICATE_B64}"
: "${APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD:?Missing APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD}"
: "${APPLE_PROVISIONING_PROFILE_B64:?Missing APPLE_PROVISIONING_PROFILE_B64}"
: "${OFJ_EXPECTED_WIDGET_BUNDLE_ID:?Expected lane widget bundle ID is required}"
: "${RUNNER_TEMP:?RUNNER_TEMP is required on the hosted runner}"
: "${GITHUB_ENV:?GITHUB_ENV is required on GitHub Actions}"

signing_root="${RUNNER_TEMP}/openfoodjournal-signing"
certificate_path="${signing_root}/distribution.p12"
profile_path="${signing_root}/distribution.mobileprovision"
profile_plist="${signing_root}/distribution.plist"
widget_profile_path="${signing_root}/widget.mobileprovision"
widget_profile_plist="${signing_root}/widget.plist"
keychain_path="${signing_root}/build.keychain-db"
keychain_password="$(openssl rand -hex 32)"

umask 077
mkdir -p "${signing_root}"
printf '%s' "${APPLE_DISTRIBUTION_CERTIFICATE_B64}" | /usr/bin/base64 -D > "${certificate_path}"
printf '%s' "${APPLE_PROVISIONING_PROFILE_B64}" | /usr/bin/base64 -D > "${profile_path}"
# Fail closed on the independent extension profile before configuring signing.
security cms -D -i "${profile_path}" > "${profile_plist}"
if [[ -n "${APPLE_WIDGET_PROVISIONING_PROFILE_B64:-}" ]]; then
  printf '%s' "${APPLE_WIDGET_PROVISIONING_PROFILE_B64}" | /usr/bin/base64 -D > "${widget_profile_path}"
elif [[ "${OFJ_ALLOW_PREVIEW_WIDGET_PROVISIONING:-}" == "1" ]]; then
  # The resolver independently requires the literal Preview App ID, account,
  # testflight branch and trusted workflow event. No production mutation.
  python3 .github/scripts/resolve-preview-widget-profile.py "${profile_plist}" "${widget_profile_path}"
else
  echo "Missing APPLE_WIDGET_PROVISIONING_PROFILE_B64 for the widget extension." >&2
  exit 1
fi
security cms -D -i "${widget_profile_path}" > "${widget_profile_plist}"
team_id="$(jq -er '.teamID' ci/release-config.json)"
python3 .github/scripts/verify-widget-profile.py \
  "${widget_profile_plist}" "${team_id}.${OFJ_EXPECTED_WIDGET_BUNDLE_ID}" "${team_id}" "${profile_plist}"

security create-keychain -p "${keychain_password}" "${keychain_path}"
security set-keychain-settings -lut 21600 "${keychain_path}"
security unlock-keychain -p "${keychain_password}" "${keychain_path}"
security import "${certificate_path}" \
  -P "${APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD}" \
  -A \
  -f pkcs12 \
  -k "${keychain_path}"
security set-key-partition-list \
  -S apple-tool:,apple:,codesign: \
  -s \
  -k "${keychain_password}" \
  "${keychain_path}"
security list-keychains -d user -s "${keychain_path}"

profile_uuid="$(/usr/libexec/PlistBuddy -c 'Print :UUID' "${profile_plist}")"
profile_name="$(/usr/libexec/PlistBuddy -c 'Print :Name' "${profile_plist}")"
widget_profile_uuid="$(/usr/libexec/PlistBuddy -c 'Print :UUID' "${widget_profile_plist}")"
widget_profile_name="$(/usr/libexec/PlistBuddy -c 'Print :Name' "${widget_profile_plist}")"
runner_account="$(id -un)"
runner_home_dir="$(dscl . -read "/Users/${runner_account}" NFSHomeDirectory | awk '{print $2}')"
installed_profile_dir="${runner_home_dir}/Library/MobileDevice/Provisioning Profiles"
installed_profile_path="${installed_profile_dir}/${profile_uuid}.mobileprovision"

mkdir -p "${installed_profile_dir}"
cp "${profile_path}" "${installed_profile_path}"
cp "${widget_profile_path}" "${installed_profile_dir}/${widget_profile_uuid}.mobileprovision"

printf 'OFJ_PROFILE_NAME=%s\n' "${profile_name}" >> "${GITHUB_ENV}"
printf 'OFJ_WIDGET_PROFILE_NAME=%s\n' "${widget_profile_name}" >> "${GITHUB_ENV}"
printf 'OFJ_KEYCHAIN_PATH=%s\n' "${keychain_path}" >> "${GITHUB_ENV}"
echo "Installed distribution signing assets for profile ${profile_name}."
