#!/bin/bash
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT
mkdir -p "${tmp}/repo/ci" "${tmp}/bin"
cd "${tmp}/repo"
git init -q
git -c user.name=Fixture -c user.email=fixture@example.invalid commit --allow-empty -qm fixture
commit="$(git rev-parse HEAD)"
printf '%s\n' '{"publicReleaseTagPrefix":"v"}' > ci/release-config.json
jq -n --arg sha "${commit}" '{version:"1.6.1",buildNumber:"2",commitSHA:$sha}' > manifest.json
printf '%s\n' 'Reviewed release notes.' '' 'Second paragraph.' > whats-new.txt
export GITHUB_REPOSITORY=fixture/repository RUNNER_TEMP="${tmp}"
export FAKE_RELEASE="${tmp}/release.json" FAKE_CREATE="${tmp}/create.args"
printf '%s\n' '[]' > "${FAKE_RELEASE}"
cat > "${tmp}/bin/gh" <<'MOCK'
#!/bin/bash
set -euo pipefail
case "$1 $2" in
  "api repos/fixture/repository/releases?per_page=100") cat "$FAKE_RELEASE" ;;
  "release create") printf '%s\n' "$@" > "$FAKE_CREATE" ;;
  *) echo "Unexpected fake gh call" >&2; exit 1 ;;
esac
MOCK
chmod +x "${tmp}/bin/gh"
export PATH="${tmp}/bin:${PATH}"
prepare() { bash "${script_dir}/prepare-github-app-store-release.sh" manifest.json whats-new.txt; }
prepare
[[ -s "${FAKE_CREATE}" ]]
jq -n --arg sha "${commit}" --rawfile body "${tmp}/github-app-store-release-notes.md"   '[{tag_name:"v1.6.1",draft:true,target_commitish:$sha,body:$body,assets:[{name:"release-manifest.json"},{name:"whats-new.txt"}]}]' > "${FAKE_RELEASE}"
rm "${FAKE_CREATE}"
# Replay the exact existing draft, as a separate App Review dispatch does.
prepare
[[ ! -e "${FAKE_CREATE}" ]]
# GitHub may omit a final newline; tolerate only trailing newline differences.
jq '.[0].body |= sub("\\n+$";"")' "${FAKE_RELEASE}" > edited.json
mv edited.json "${FAKE_RELEASE}"
prepare
cp "${FAKE_RELEASE}" valid.json
reject() {
  if prepare; then echo "Unexpected draft acceptance" >&2; exit 1; fi
  [[ ! -e "${FAKE_CREATE}" ]]
}
jq '.[0].body += "unreviewed change"' valid.json > "${FAKE_RELEASE}"
reject
jq '.[0].target_commitish = "wrong-commit"' valid.json > "${FAKE_RELEASE}"
reject
jq '.[0].assets = [{name:"release-manifest.json"}]' valid.json > "${FAKE_RELEASE}"
reject
echo "App Store draft create/reuse regression passed."
