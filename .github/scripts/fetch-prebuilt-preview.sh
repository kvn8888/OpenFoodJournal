#!/bin/bash
# Find and unpack the unsigned Preview archive that PR validation built for
# this exact Git tree (Cloud CI job "prebuild-preview"). Prints nothing and
# exits 0 with found=false when there is none, so the deploy falls back to a
# clean archive.
# Usage: fetch-prebuilt-preview.sh DEST_DIR   (needs GH_TOKEN, GITHUB_REPOSITORY)
set -euo pipefail
dest="$1"
tree="$(git rev-parse 'HEAD^{tree}')"
name="preview-prebuilt-${tree}"
out="${GITHUB_OUTPUT:-/dev/stdout}"

# Only artifacts produced by runs whose head branch lives in this repository.
repo_id="$(gh api "repos/${GITHUB_REPOSITORY}" --jq .id)"
artifact="$(gh api "repos/${GITHUB_REPOSITORY}/actions/artifacts?name=${name}&per_page=20" \
  --jq "[.artifacts[] | select(.expired == false and .workflow_run.head_repository_id == ${repo_id})] | sort_by(.created_at) | last | .id // empty")"
if [[ -z "${artifact}" ]]; then
  echo "No prebuilt Preview archive for tree ${tree}; using a clean archive."
  echo "found=false" >> "${out}"
  exit 0
fi

mkdir -p "${dest}"
gh api "repos/${GITHUB_REPOSITORY}/actions/artifacts/${artifact}/zip" > "${dest}/artifact.zip"
(cd "${dest}" && unzip -q artifact.zip && rm artifact.zip && tar -xzf OFJPreview-unsigned.xcarchive.tgz && rm OFJPreview-unsigned.xcarchive.tgz)
archive="${dest}/OFJPreview.xcarchive"
recorded_tree="$(cat "${dest}/source-tree.txt")"
if [[ ! -d "${archive}/Products/Applications" || "${recorded_tree}" != "${tree}" ]]; then
  echo "::warning::Prebuilt Preview archive ${artifact} is incomplete or for another tree; using a clean archive."
  echo "found=false" >> "${out}"
  exit 0
fi
echo "Using prebuilt Preview archive (artifact ${artifact}) for tree ${tree}."
echo "found=true" >> "${out}"
echo "archive=${archive}" >> "${out}"
