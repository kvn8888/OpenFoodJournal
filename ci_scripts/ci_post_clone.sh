#!/bin/bash
set -euo pipefail
case "${CI_WORKFLOW:-}" in
  'OFJ Pilot · Simulator tests'|'OFJ Pilot · Device validation') ;;
  *) exit 0 ;;
esac
# Apple reports both action checks on the PR head, even when it builds a merge.
# Bind a successful result to the exact source tree the GitHub gate can verify.
cd "${CI_PRIMARY_REPOSITORY_PATH:?}"
source_tree=$(git rev-parse "${CI_PULL_REQUEST_SOURCE_COMMIT:?}^{tree}")
checkout_tree=$(git rev-parse 'HEAD^{tree}')
if [[ "$checkout_tree" != "$source_tree" ]]; then
  echo "The Apple checkout differs from the PR source. Use GitHub for this merge tree." >&2
  exit 1
fi
echo "Xcode Cloud validating Git tree $checkout_tree"
