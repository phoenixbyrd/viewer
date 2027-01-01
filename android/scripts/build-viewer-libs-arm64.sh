#!/bin/bash
# Compile upstream viewer libraries for Android arm64-v8a ONLY.
# No desktop target is built. Desktop preservation is by construction:
# this script only adds -DLL_ANDROID/-DANDROID defines and include paths;
# no upstream source file is modified.
# Prereq: build-deps-arm64.sh. Usage:
#   ANDROID_NDK=/path/to/ndk SL_DEPS=~/sl-android-deps ./build-viewer-libs-arm64.sh [lib...]
set -uo pipefail
NDK="${ANDROID_NDK:?set ANDROID_NDK}"
API="${ANDROID_API:-26}"
DEPS="${SL_DEPS:-$HOME/sl-android-deps}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
BIN="$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin"
CXX="$BIN/aarch64-linux-android${API}-clang++"
OUT="${SL_OUT:-$ROOT/build-android-arm64}"; mkdir -p "$OUT"
FLAGS="-std=c++20 -O1 -fPIC -DLL_USESYSTEMLIBS=1 -DLL_LINUX=1 -DLL_ANDROID=1 -DANDROID"
for d in llcommon llmath llxml llfilesystem llmeshoptimizer; do FLAGS="$FLAGS -I$ROOT/indra/$d"; done
FLAGS="$FLAGS -I$DEPS/boost_1_90_0 -I$DEPS -I$DEPS/apr-1.7.6/include -I$DEPS/apr-util-1.6.3/include -I$DEPS/expat-2.6.4/lib"
FLAGS="$FLAGS -Wno-deprecated-declarations -Wno-unused-command-line-argument"
LIBS="${*:-llmath llcommon llxml}"
fail=0; total=0; ok=0
for lib in $LIBS; do
  mkdir -p "$OUT/$lib"
  for f in "$ROOT/indra/$lib"/*.cpp; do
    [ "$(basename "$f")" = llprofiler.cpp ] && continue # Tracy-only, upstream excludes when USE_TRACY=OFF
    n=$(basename "$f" .cpp); total=$((total+1))
    if $CXX $FLAGS -c "$f" -o "$OUT/$lib/$n.o" >"$OUT/$lib/$n.log" 2>&1; then
      ok=$((ok+1)); echo "OK   $lib/$n.cpp"
    else
      fail=$((fail+1)); echo "FAIL $lib/$n.cpp: $(grep -m1 'error:' "$OUT/$lib/$n.log")"
    fi
  done
  # archive whatever compiled
  "$BIN/llvm-ar" rcs "$OUT/lib$lib.a" "$OUT/$lib"/*.o 2>/dev/null || true
done
echo "arm64-v8a: $ok/$total translation units compiled, $fail failed (logs in $OUT)"
[ "$fail" -eq 0 ]
