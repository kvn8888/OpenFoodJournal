#!/bin/bash
# Experimental (exp-turbo): capture tab roots without XCUITest. Installs the
# Debug simulator app on a booted simulator, launches it straight onto each
# tab with the screenshot fixture store, and grabs the screen with
# `simctl io screenshot`, in light and then dark.
# Usage: deeplink-shots.sh UDID APP_PATH OUT_DIR
set -euo pipefail
udid="$1"; app="$2"; out="$3"
routes=(journal foodBank history assistant)
settle="${OFJ_DEEPLINK_SETTLE_SECONDS:-4}"
bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "${app}/Info.plist")"
mkdir -p "${out}"

start=$(date +%s)
xcrun simctl install "${udid}" "${app}"
echo "install=$(( $(date +%s) - start ))" >> "${out}/timings.txt"
for theme in light dark; do
  t=$(date +%s)
  xcrun simctl ui "${udid}" appearance "${theme}"
  for route in "${routes[@]}"; do
    SIMCTL_CHILD_OFJ_UI_TEST_MODE=1 SIMCTL_CHILD_OFJ_SCREENSHOT_MODE=1 \
    SIMCTL_CHILD_OFJ_SCREENSHOT_ROUTE="${route}" SIMCTL_CHILD_TZ=UTC \
      xcrun simctl launch --terminate-running-process "${udid}" "${bundle_id}" \
        -AppleLanguages '(en)' -AppleLocale en_US \
        -UIPreferredContentSizeCategoryName UICTContentSizeCategoryL > /dev/null
    sleep "${settle}"
    xcrun simctl io "${udid}" screenshot --type=png "${out}/${route}-${theme}.png" > /dev/null 2>&1
  done
  echo "capture_${theme}=$(( $(date +%s) - t ))" >> "${out}/timings.txt"
done
xcrun simctl terminate "${udid}" "${bundle_id}" || true

count=$(find "${out}" -name '*.png' | wc -l | tr -d ' ')
echo "images=${count}" >> "${out}/timings.txt"
{
  echo '<!doctype html><meta charset="utf-8"><title>OFJ deep-link screenshots</title>'
  echo '<style>body{font:15px system-ui;margin:24px}div{display:grid;grid-template-columns:repeat(auto-fit,minmax(220px,1fr));gap:16px}img{width:100%;border-radius:16px}</style>'
  echo '<h1>Deep-link screenshots (experimental)</h1><p>Synthetic fixture data. Tab roots only.</p><div>'
  for f in "${out}"/*.png; do n="$(basename "$f")"; echo "<figure><img src=\"$n\"><figcaption>$n</figcaption></figure>"; done
  echo '</div>'
} > "${out}/index.html"
[[ "${count}" -eq $(( ${#routes[@]} * 2 )) ]]
