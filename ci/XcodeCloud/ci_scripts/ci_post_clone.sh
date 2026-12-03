#!/bin/bash
set -euo pipefail
exec "${CI_PRIMARY_REPOSITORY_PATH:?}/ci_scripts/ci_post_clone.sh"
