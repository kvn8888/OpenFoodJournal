#!/bin/bash

set -euo pipefail

if [[ "$#" -ne 5 && "$#" -ne 6 ]]; then
  echo "Usage: verify-signed-ipa.sh IPA_PATH EXPECTED_BUNDLE_ID EXPECTED_TEAM_ID EXPECTED_CLOUDKIT_CONTAINER EXPECTED_DISPLAY_NAME [EXPECTED_WIDGET_BUNDLE_ID]" >&2
  exit 64
fi

ipa_path="$1"
expected_bundle_id="$2"
expected_team_id="$3"
expected_cloudkit_container="$4"
expected_display_name="$5"
expected_widget_bundle_id="${6:-}"

if [[ ! -f "${ipa_path}" ]]; then
  echo "IPA file not found: ${ipa_path}" >&2
  exit 1
fi

work_dir="$(mktemp -d)"
trap 'rm -rf "${work_dir}"' EXIT

unzip -q "${ipa_path}" -d "${work_dir}"
app_bundles=("${work_dir}"/Payload/*.app)
if [[ "${#app_bundles[@]}" -ne 1 || ! -d "${app_bundles[0]}" ]]; then
  echo "Expected exactly one .app bundle inside Payload/." >&2
  exit 1
fi
app_bundle="${app_bundles[0]}"

info_plist="${app_bundle}/Info.plist"
if [[ ! -f "${info_plist}" ]]; then
  echo "Missing Info.plist in ${app_bundle}." >&2
  exit 1
fi

actual_bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "${info_plist}")"
actual_display_name="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleDisplayName' "${info_plist}")"

if [[ "${actual_bundle_id}" != "${expected_bundle_id}" ]]; then
  echo "IPA CFBundleIdentifier is ${actual_bundle_id}, expected ${expected_bundle_id}." >&2
  exit 1
fi

if [[ "${actual_display_name}" != "${expected_display_name}" ]]; then
  echo "IPA CFBundleDisplayName is ${actual_display_name}, expected ${expected_display_name}." >&2
  exit 1
fi

entitlements_plist="${work_dir}/entitlements.plist"
codesign -d --entitlements - --xml "${app_bundle}" > "${entitlements_plist}" 2>/dev/null
entitlements_json="$(plutil -convert json -o - "${entitlements_plist}")"

expected_app_id="${expected_team_id}.${expected_bundle_id}"
if ! jq -e \
  --arg app_id "${expected_app_id}" \
  --arg ck "${expected_cloudkit_container}" \
  '
    .["application-identifier"] == $app_id
    and .["com.apple.developer.icloud-container-identifiers"] == [$ck]
    and ((.["com.apple.developer.icloud-services"] // []) | index("CloudKit") != null)
    and .["com.apple.developer.healthkit"] == true
  ' <<< "${entitlements_json}" >/dev/null
then
  echo "Signed IPA entitlements failed isolation verification." >&2
  echo "Expected application-identifier=${expected_app_id}, cloudKit=${expected_cloudkit_container}" >&2
  echo "Actual entitlements: ${entitlements_json}" >&2
  exit 1
fi

embedded_profile="${app_bundle}/embedded.mobileprovision"
if [[ -f "${embedded_profile}" ]]; then
  profile_plist="${work_dir}/embedded-profile.plist"
  security cms -D -i "${embedded_profile}" > "${profile_plist}"
  if ! python3 - "${profile_plist}" "${expected_app_id}" "${expected_team_id}" "${expected_cloudkit_container}" <<'PY'
import plistlib, sys

plist_path, expected_app_id, expected_team_id, expected_ck = sys.argv[1:5]
with open(plist_path, "rb") as f:
    profile = plistlib.load(f)

entitlements = profile.get("Entitlements", {})
app_id = entitlements.get("application-identifier")
team_ids = profile.get("TeamIdentifier", [])
ck_containers = entitlements.get("com.apple.developer.icloud-container-identifiers", [])
if isinstance(ck_containers, str):
    ck_containers = [ck_containers]

ok = (
    app_id == expected_app_id
    and expected_team_id in team_ids
    and ck_containers == [expected_ck]
)
if not ok:
    print(
        f"Embedded provisioning profile mismatch: app_id={app_id}, teams={team_ids}, ck={ck_containers}",
        file=sys.stderr,
    )
    sys.exit(1)
PY
  then
    echo "Embedded provisioning profile failed isolation verification." >&2
    exit 1
  fi
fi


# The launch-only widget extension owns a distinct App ID and grants no
# shared/health/cloud capabilities. All nested bundles must be accounted for.
widget_count=0
widget_bundle=""
for candidate in "${app_bundle}"/PlugIns/*.appex; do
  [[ -d "${candidate}" ]] || continue
  widget_count=$((widget_count + 1))
  widget_bundle="${candidate}"
done
if [[ -n "${expected_widget_bundle_id}" ]]; then
  if [[ "${expected_widget_bundle_id}" != "${expected_bundle_id}.widgets" || "${widget_count}" -ne 1 ]]; then
    echo "Expected exactly one lane-matched widget extension in signed IPA." >&2
    exit 1
  fi
  widget_info="${widget_bundle}/Info.plist"
  if [[ ! -f "${widget_info}" ]]; then
    echo "Widget Info.plist missing." >&2
    exit 1
  fi
  # The nested app extension's marketing and CI build versions must match.
  for key in CFBundleShortVersionString CFBundleVersion; do
    parent_version="$(/usr/libexec/PlistBuddy -c "Print :${key}" "${info_plist}")"
    widget_version="$(/usr/libexec/PlistBuddy -c "Print :${key}" "${widget_info}")"
    if [[ "${parent_version}" != "${widget_version}" ]]; then
      echo "Widget ${key} must match containing application." >&2
      exit 1
    fi
  done
  if [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "${widget_info}")" != "${expected_widget_bundle_id}" ||
        "$(/usr/libexec/PlistBuddy -c 'Print :NSExtension:NSExtensionPointIdentifier' "${widget_info}")" != 'com.apple.widgetkit-extension' ]]; then
    echo "Widget bundle identity or extension point mismatch." >&2
    exit 1
  fi

  widget_entitlements="${work_dir}/widget-entitlements.plist"
  codesign -d --entitlements - --xml "${widget_bundle}" > "${widget_entitlements}" 2>/dev/null
  widget_app_id="${expected_team_id}.${expected_widget_bundle_id}"
  python3 - "${widget_entitlements}" "${widget_app_id}" <<'PYENT'
import plistlib, sys
from pathlib import Path
with Path(sys.argv[1]).open("rb") as handle:
    values = plistlib.load(handle)
expected_id = sys.argv[2]
forbidden = [
    "com.apple.developer.icloud-container-identifiers",
    "com.apple.developer.icloud-services",
    "com.apple.developer.ubiquity-container-identifiers",
    "com.apple.developer.ubiquity-kvstore-identifier",
    "com.apple.developer.healthkit",
    "com.apple.developer.healthkit.access",
    "com.apple.security.application-groups",
]
if (values.get("application-identifier") != expected_id or
    any(values.get(key) for key in forbidden) or
    values.get("get-task-allow") is True or
    not set(values.get("keychain-access-groups", [])).issubset({expected_id, "com.apple.token"})):
    raise SystemExit("Signed widget failed least-privilege or bundle identity verification.")
PYENT

  if [[ -f "${widget_bundle}/embedded.mobileprovision" ]]; then
    widget_profile="${work_dir}/widget-profile.plist"
    security cms -D -i "${widget_bundle}/embedded.mobileprovision" > "${widget_profile}"
    if [[ -f "${work_dir}/embedded-profile.plist" ]]; then
      python3 .github/scripts/verify-widget-profile.py \
        "${widget_profile}" "${widget_app_id}" "${expected_team_id}" "${work_dir}/embedded-profile.plist"
    else
      python3 .github/scripts/verify-widget-profile.py \
        "${widget_profile}" "${widget_app_id}" "${expected_team_id}"
    fi
  fi
  echo "Verified signed widget bundle: ${expected_widget_bundle_id}."
elif [[ "${widget_count}" -ne 0 ]]; then
  echo "IPA contains an unexpected, unverified extension." >&2
  exit 1
fi

echo "Verified signed IPA: ${actual_bundle_id} (${actual_display_name}) -> ${expected_cloudkit_container}."
