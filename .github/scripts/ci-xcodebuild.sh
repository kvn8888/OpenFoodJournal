#!/bin/bash
set -euo pipefail

# Unsigned Cloud CI builds share this job's DerivedData. Only compiler cache
# entries are eligible for reuse on a later runner.
derived_data="${RUNNER_TEMP:?}/DerivedData"
exec xcodebuild \
  -project OpenFoodJournal.xcodeproj \
  -derivedDataPath "${derived_data}" \
  -showBuildTimingSummary \
  CODE_SIGNING_ALLOWED=NO \
  COMPILER_INDEX_STORE_ENABLE=NO \
  ENABLE_PREVIEWS=NO \
  COMPILATION_CACHE_ENABLE_CACHING=YES \
  SWIFT_ENABLE_COMPILE_CACHE=YES \
  CLANG_ENABLE_COMPILE_CACHE=YES \
  SWIFT_ENABLE_EXPLICIT_MODULES=YES \
  COMPILATION_CACHE_CAS_PATH="${derived_data}/CompilationCache.noindex" \
  COMPILATION_CACHE_LIMIT_SIZE=2G \
  "$@"
