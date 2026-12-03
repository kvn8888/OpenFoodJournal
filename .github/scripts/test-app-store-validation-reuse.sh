#!/bin/bash
# Fixture checks for app-store-validation-reuse.sh with a stubbed `gh`.
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
cd "$fixture"
git init -q
git config user.name "CI fixture"
git config user.email "ci@example.invalid"
mkdir -p ci .github/scripts OpenFoodJournal OpenFoodJournalTests bin
cp "$scripts/app-store-validation-reuse.sh" "$scripts/verify-promotion.sh" .github/scripts/
cat > ci/release-config.json <<'JSON'
{"appStoreAppID":"100","preview":{"appStoreAppID":"200","bundleIdentifier":"b.preview",
 "cloudKitContainerIdentifier":"iCloud.b.preview","xcodeConfiguration":"Preview","tagPrefix":"preview/"}}
JSON
touch OpenFoodJournal/App.swift OpenFoodJournalTests/AppTests.swift
git add . && git commit -qm base
git tag preview/1.6-10
jq -n --arg c "$(git rev-parse HEAD)" '{schemaVersion:3, manifestKind:"preview-uat", appStoreAppID:"200",
  bundleIdentifier:"b.preview", cloudKitContainerIdentifier:"iCloud.b.preview", xcodeConfiguration:"Preview",
  buildID:"bid", buildNumber:"10", version:"1.6", ipaSHA256:"x", primaryLocale:"en-US", whatsNew:"n",
  whatsNewSHA256:"s", whatToTest:"t", commitSHA:$c, releaseNotes:{requiresHumanApproval:true}}' > "$fixture/manifest.json"
# Stub: `gh release download TAG --pattern release-manifest.json --dir DIR`
cat > bin/gh <<STUB
#!/bin/bash
dir=""; while [[ \$# -gt 0 ]]; do [[ "\$1" == --dir ]] && dir="\$2"; shift; done
cp "$fixture/manifest.json" "\$dir/release-manifest.json"
STUB
chmod +x bin/gh
export PATH="$fixture/bin:$PATH"
check() {
  : > out
  GITHUB_OUTPUT=out GITHUB_STEP_SUMMARY= bash .github/scripts/app-store-validation-reuse.sh >/dev/null
  grep -qx "reused=$1" out || { echo "Expected reused=$1 at: $2" >&2; cat out >&2; exit 1; }
}
echo docs > README.md && git add . && git commit -qm docs
check true "docs-only change after the Preview build"
DISABLE_REUSE=true check false "reuse disabled"
echo test >> OpenFoodJournalTests/AppTests.swift && git commit -qam tests
check false "test change after the Preview build"
git reset -q --hard HEAD^
echo app >> OpenFoodJournal/App.swift && git commit -qam app
check false "app change after the Preview build"
git reset -q --hard HEAD^
git tag -d preview/1.6-10 >/dev/null
check false "no Preview build reachable"
echo "App Store validation reuse fixtures passed."
