#!/bin/bash
# Host-side translator test only (not a desktop viewer build).
# Compiles indra/llrender/llgles.cpp + the harness and runs it over
# the full shader corpus.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
OUT="${TMPDIR:-/tmp}/test_gles_translate"
${CXX:-c++} -std=c++17 -O1 -Wall -Wextra \
    -I"$ROOT/indra/llrender" \
    "$ROOT/indra/llrender/llgles.cpp" \
    "$ROOT/android/gles/tests/test_gles_translate.cpp" \
    -o "$OUT"
"$OUT" "$ROOT/indra/newview/app_settings/shaders" "$@"
