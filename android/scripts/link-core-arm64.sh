#!/bin/bash
# Link the Android viewer shared library (libmain.so for SDLActivity;
# SL_LINK_OUT overrides the output path, default $SL_OUT/libmain.so).
# Formerly libslcore.so core-only; now includes newview (the application)
# so SDL_main is exported. Core-only audit: build without newview and
# set SL_NO_UNDEFINED=0. (arm64-v8a ONLY, no desktop build):
# upstream viewer libraries (llcommon llmath llxml llfilesystem
# llmeshoptimizer llimage llimagej2coj llmessage llcorehttp llinventory
# llcharacter llprimitive llphysicsextensionsos llplugin llappearance
# llaudio llrender llwindow llui), the android/mobile modules and all
# cross-compiled deps, into libslcore.so. Extra system libraries beyond
# libc/libm/libdl/liblog/libz are the Android GLES/EGL/android/OpenSLES
# NEEDED entries SDL3/OpenAL/llrender require. Desktop-GL symbols that
# GLES does not provide are reported by the audit at the end; the link
# uses --no-undefined only if SL_NO_UNDEFINED=1 (default) — set
# SL_NO_UNDEFINED=0 to link and list the exact missing GL symbols.
# Prereq: build-deps-arm64.sh and build-viewer-libs-arm64.sh with all
# libraries above.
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
LINK_OUT="${SL_LINK_OUT:-$OUT/libmain.so}"
"$CXX" -shared -fPIC -o "$LINK_OUT" \
  -Wl,--whole-archive \
    "$OUT/libllcommon.a" "$OUT/libllmath.a" "$OUT/libllxml.a" \
    "$OUT/libllfilesystem.a" "$OUT/libllmeshoptimizer.a" "$OUT/libllimage.a" \
    "$OUT/libllimagej2coj.a" "$OUT/libllmessage.a" "$OUT/libllcorehttp.a" \
    "$OUT/libllinventory.a" "$OUT/libllcharacter.a" \
    "$OUT/libllprimitive.a" "$OUT/libllphysicsextensionsos.a" \
    "$OUT/libllplugin.a" "$OUT/libllappearance.a" \
    "$OUT/libllaudio.a" "$OUT/libllrender.a" \
    "$OUT/libllwindow.a" "$OUT/libllui.a" \
    "$OUT/libnewview.a" "$OUT/liblogin.a" \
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
    "$DEPS/colladadom-install/lib/libcollada14dom.a" \
    "$DEPS/libxml2-install/lib/libxml2.a" \
    "$DEPS/minizip-ng-install/lib/libminizip.a" \
    "$DEPS/hunspell-install/lib/libhunspell.a" \
    "$DEPS/SDL3-install/lib/libSDL3.a" \
    "$DEPS/freetype-install/lib/libfreetype.a" \
    "$DEPS/freealut-install/lib/libalut.a" \
    "$DEPS/openal-install/lib/libopenal.a" \
    "$DEPS/libvorbis-install/lib/libvorbisfile.a" \
    "$DEPS/libvorbis-install/lib/libvorbisenc.a" \
    "$DEPS/libvorbis-install/lib/libvorbis.a" \
    "$DEPS/libogg-install/lib/libogg.a" \
    "$DEPS/libtinygltf.a" \
  -Wl,--end-group \
  $([ "${SL_NO_UNDEFINED:-1}" = 1 ] && echo -Wl,--no-undefined) \
  -llog -lz -ldl -lm -landroid -lEGL -lGLESv3 -lGLESv2 -lGLESv1_CM -lOpenSLES
echo "linked $LINK_OUT"
# Release packaging: keep unstripped copy for symbolication, strip the
# shipped library, and stage libc++_shared.so (a NEEDED entry) beside it
# so build-apk-arm64.sh packages both.
cp "$LINK_OUT" "$LINK_OUT.unstripped"
"$BIN/llvm-strip" --strip-all "$LINK_OUT"
cp "$NDK/toolchains/llvm/prebuilt/linux-x86_64/sysroot/usr/lib/aarch64-linux-android/libc++_shared.so" "$(dirname "$LINK_OUT")/libc++_shared.so"
file "$LINK_OUT"
ls -lh "$LINK_OUT"
echo "undefined symbols in $LINK_OUT: $("$BIN/llvm-nm" -u "$LINK_OUT" | grep -c ' U ' || true)"
"$BIN/llvm-readelf" -d "$LINK_OUT" | grep NEEDED
