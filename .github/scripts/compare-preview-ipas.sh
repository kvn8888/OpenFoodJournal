#!/bin/bash
# Shadow check: compare the IPA from the prebuilt path with the IPA from the
# clean archive for the same commit and build number. Entitlements, Info.plist
# and the bundle's file list must match; executable differences are reported.
# Usage: compare-preview-ipas.sh CLASSIC_IPA PREBUILT_IPA
set -euo pipefail
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
status=0
for kind in classic prebuilt; do
  ipa="$1"; shift || true
  mkdir -p "${work}/${kind}"
  unzip -q "${ipa}" -d "${work}/${kind}"
  app="$(find "${work}/${kind}/Payload" -maxdepth 1 -name '*.app' | head -n 1)"
  codesign -d --entitlements - --xml "${app}" 2>/dev/null | plutil -convert json -o - - | jq -S . > "${work}/${kind}-entitlements.json"
  plutil -convert json -o - "${app}/Info.plist" | jq -S . > "${work}/${kind}-info.json"
  # Names derived from the binary differ between two builds of the same tree:
  # dSYM symbol files are named by Mach-O UUID and the App Intents NLU version
  # file by a content hash. Compare those by shape, not by name.
  (cd "${work}/${kind}" && find . -type f ! -path '*/_CodeSignature/*' \
    | sed -E -e 's#^(\./Symbols/)[0-9A-F-]{36}(\.symbols)$#\1<uuid>\2#' \
             -e 's#(/Metadata\.appintents/nlu/)[0-9a-f]{32}(\.version)$#\1<hash>\2#' \
    | sort) > "${work}/${kind}-files.txt"
  exe="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "${app}/Info.plist")"
  cp "${app}/${exe}" "${work}/${kind}-exe"
  codesign --remove-signature "${work}/${kind}-exe"
  shasum -a 256 "${work}/${kind}-exe" | awk '{print $1}' > "${work}/${kind}-exe.sha"
done
for part in entitlements.json info.json files.txt; do
  if diff -u "${work}/classic-${part}" "${work}/prebuilt-${part}"; then
    echo "match: ${part}"
  else
    echo "::error::Prebuilt Preview IPA differs from the clean archive in ${part}."
    status=1
  fi
done
if cmp -s "${work}/classic-exe.sha" "${work}/prebuilt-exe.sha"; then
  echo "match: executable (unsigned bytes)"
else
  echo "::warning::Executables differ after removing signatures (non-deterministic build output or different inputs)."
fi
exit "${status}"
