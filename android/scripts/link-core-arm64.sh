#!/bin/bash
# Link the Android core shared library (arm64-v8a ONLY, no desktop build):
# upstream llcommon+llmath+llxml+llfilesystem+llmeshoptimizer+llimage+llimagej2coj
# +llmessage+llcorehttp+llinventory+llcharacter, the
# android/mobile modules, compiled Boost, APR/APR-util, Expat and
# meshoptimizer, into libslcore.so with --no-undefined so every symbol
# must resolve against Android system libraries (libc/libm/libdl/liblog/
# libc++_shared from the NDK sysroot).
# Prereq: build-deps-arm64.sh and build-viewer-libs-arm64.sh
#   llmath llcommon llxml llfilesystem llmeshoptimizer llimage llimagej2coj llmessage llcorehttp llinventory llcharacter
# Usage: ANDROID_NDK=/path/to/ndk SL_DEPS=... SL_OUT=... ./link-core-arm64.sh
set -euo pipefail
NDK="${ANDROID_NDK:?set ANDROID_NDK}"
API="${ANDROID_API:-26}"
DEPS="${SL_DEPS:-$HOME/sl-android-deps}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
BIN="$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin"
CXX="$BIN/aarch64-linux-android${API}-clang++"
OUT="${SL_OUT:-$ROOT/build-android-arm64}"; mkdir -p "$OUT/mobile"

# Mobile modules (portable C++17, see android/mobile/)
for f in "$ROOT"/android/mobile/llmobile*.cpp; do
  "$CXX" -std=c++17 -O1 -fPIC -c "$f" -o "$OUT/mobile/$(basename "$f" .cpp).o"
done
"$BIN/llvm-ar" rcs "$OUT/libllmobile.a" "$OUT/mobile"/*.o

# --whole-archive on the viewer/mobile archives so the undefined-symbol
# audit covers every translation unit, not just referenced ones.
"$CXX" -shared -fPIC -o "$OUT/libslcore.so" \
  -Wl,--whole-archive \
    "$OUT/libllcommon.a" "$OUT/libllmath.a" "$OUT/libllxml.a" \
    "$OUT/libllfilesystem.a" "$OUT/libllmeshoptimizer.a" "$OUT/libllimage.a" \
    "$OUT/libllimagej2coj.a" "$OUT/libllmessage.a" "$OUT/libllcorehttp.a" \
    "$OUT/libllinventory.a" "$OUT/libllcharacter.a" \
    "$OUT/libllmobile.a" \
  -Wl,--no-whole-archive \
  -Wl,--start-group \
    "$DEPS"/boost-arm64/libboost_*.a \
    "$DEPS/apr-util-1.6.3/.libs/libaprutil-1.a" \
    "$DEPS/apr-1.7.6/.libs/libapr-1.a" \
    "$DEPS/expat-2.6.4/lib/.libs/libexpat.a" \
    "$DEPS/libmeshoptimizer.a" \
    "$DEPS/libpng-1.6.53/.libs/libpng16.a" \
    "$DEPS/libjpeg-turbo-build/libjpeg.a" \
    "$DEPS/openjpeg-build/bin/libopenjp2.a" \
    "$DEPS/curl-7.54.1/lib/.libs/libcurl.a" \
    "$DEPS/openssl-install/lib/libssl.a" \
    "$DEPS/openssl-install/lib/libcrypto.a" \
    "$DEPS/nghttp2-build/lib/libnghttp2.a" \
  -Wl,--end-group \
  -Wl,--no-undefined -llog -lz -ldl -lm
echo "linked $OUT/libslcore.so"
file "$OUT/libslcore.so"
ls -lh "$OUT/libslcore.so"
echo "undefined symbols in libslcore.so: $("$BIN/llvm-nm" -u "$OUT/libslcore.so" | grep -c ' U ' || true)"
"$BIN/llvm-readelf" -d "$OUT/libslcore.so" | grep NEEDED
