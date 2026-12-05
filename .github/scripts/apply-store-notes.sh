#!/bin/bash
# Update a single App Store version locale, without bulk-syncing or deleting
# the rest of the listing.
set -euo pipefail

if [[ "$#" -ne 5 ]]; then
  echo "Usage: apply-store-notes.sh APP_ID VERSION LOCALE NOTES_FILE STORE_JSON_OR_EMPTY" >&2
  exit 64
fi

app_id="$1"
version="$2"
locale="$3"
notes="$4"
store="$5"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
bash "${script_dir}/validate-release-notes.sh" "${notes}" "${locale}"

version_id="$(
  asc versions list --app "${app_id}" --platform IOS --paginate --output json |
    jq -er --arg v "${version}" '
      [.data[] | select(.attributes.versionString == $v) | .id]
      | if length == 1 then .[0] else error("Expected exactly one version") end'
)"

whats_new="$(cat "${notes}")"
args=(--version "${version_id}" --locale "${locale}" --whats-new "${whats_new}")
if [[ -n "${store}" && -s "${store}" ]]; then
  bash "${script_dir}/validate-store-metadata.sh" "${store}"
  args+=(--description "$(jq -r '.description' "${store}")"
         --keywords "$(jq -r '.keywords' "${store}")"
         --promotional-text "$(jq -r '.promotionalText' "${store}")")
fi
asc localizations update "${args[@]}" --output json >/dev/null
asc localizations list --version "${version_id}" --paginate --output json |
  jq -e --arg locale "${locale}" --arg notes "${whats_new}" '
    [.data[] | select(.attributes.locale == $locale)] |
    length == 1 and .[0].attributes.whatsNew == $notes' >/dev/null
echo "Verified What's New for App Store version ${version} (${locale})."
