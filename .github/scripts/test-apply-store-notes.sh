#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT
export FAKE_ASC_DIR="$tmp"
export PATH="$tmp:$PATH"
cat > "$tmp/asc" <<'MOCK'
#!/bin/bash
set -euo pipefail
case "$1 $2" in
  "versions list")
    printf '%s\n' '{"data":[{"id":"old","attributes":{"versionString":"1.6"}},{"id":"target","attributes":{"versionString":"1.6.1"}}]}'
    ;;
  "localizations update")
    shift 2
    [[ "$1" == --version && "$2" == target && "$3" == --locale && "$4" == en-US && "$5" == --whats-new ]]
    printf '%s' "$6" > "$FAKE_ASC_DIR/applied"
    shift 6
    # A reviewed notes-only update must not change any other fields or locales.
    [[ "$*" == "--output json" ]]
    printf '{}\n'
    ;;
  "localizations list")
    [[ "$3" == --version && "$4" == target ]]
    jq -n --arg notes "$(cat "$FAKE_ASC_DIR/applied")" '{data:[{attributes:{locale:"en-US",whatsNew:$notes}},{attributes:{locale:"fr-FR",whatsNew:"Original"}}]}'
    ;;
  *) exit 1 ;;
esac
MOCK
chmod +x "$tmp/asc"
printf 'Full release notes\n\nAnother paragraph.\n' > "$tmp/notes"
bash "$root/apply-store-notes.sh" app 1.6.1 en-US "$tmp/notes" ""
[[ "$(cat "$tmp/applied")" == "$(cat "$tmp/notes")" ]]
if bash "$root/apply-store-notes.sh" app 9.9 en-US "$tmp/notes" ""; then
  echo "Unexpected success with missing target version." >&2
  exit 1
fi
echo "Store notes fixtures passed."
