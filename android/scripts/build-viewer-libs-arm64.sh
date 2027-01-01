#!/bin/bash
# Compile upstream viewer libraries for Android arm64-v8a ONLY.
# No desktop target is built. Desktop preservation is by construction:
# Android-specific source changes are isolated behind ANDROID guards;
# this script only adds -DLL_ANDROID/-DANDROID defines and include paths.
# Prereq: build-deps-arm64.sh. Usage:
#   ANDROID_NDK=/path/to/ndk SL_DEPS=~/sl-android-deps ./build-viewer-libs-arm64.sh [lib...]
# Env: SL_JOBS (parallel compiles, default nproc), SL_OUT (object dir).
# Objects newer than their source are reused (delete $SL_OUT for a clean build).
set -uo pipefail
NDK="${ANDROID_NDK:?set ANDROID_NDK}"
API="${ANDROID_API:-26}"
DEPS="${SL_DEPS:-$HOME/sl-android-deps}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
BIN="$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin"
CXX="$BIN/aarch64-linux-android${API}-clang++"
OUT="${SL_OUT:-$ROOT/build-android-arm64}"; mkdir -p "$OUT"
# LL_SDL_WINDOW: Android uses the SDL3 window/input backend (llwindowsdl),
# same as upstream's Linux SDL build; llgl.cpp keys SDL_GL_GetProcAddress
# off it.
FLAGS="-std=c++20 -O1 -fPIC -DLL_USESYSTEMLIBS=1 -DLL_LINUX=1 -DLL_ANDROID=1 -DANDROID -DLL_SDL_WINDOW=1"
for d in llcommon llmath llxml llfilesystem llmeshoptimizer llimage llimagej2coj llmessage llcorehttp llinventory llcharacter llprimitive llphysicsextensionsos llappearance llaudio llplugin llrender llwindow llui; do
  FLAGS="$FLAGS -I$ROOT/indra/$d"
done
FLAGS="$FLAGS -I$DEPS/boost_1_90_0 -I$DEPS -I$DEPS/meshoptimizer"
FLAGS="$FLAGS -I$DEPS/apr-1.7.6/include -I$DEPS/apr-util-1.6.3/include -I$DEPS/expat-2.6.4/lib"
FLAGS="$FLAGS -I$DEPS/libpng-1.6.53 -I$DEPS/libjpeg-turbo-3.0.4 -I$DEPS/libjpeg-turbo-build"
FLAGS="$FLAGS -I$DEPS/openjpeg-2.5.4/src/lib/openjp2 -I$DEPS/openjpeg-build/src/lib/openjp2"
FLAGS="$FLAGS -I$DEPS/openssl-install/include -I$DEPS/curl-7.54.1/include"
FLAGS="$FLAGS -I$DEPS/nghttp2-1.64.0/lib/includes -I$DEPS/nghttp2-build/lib/includes"
FLAGS="$FLAGS -I$DEPS/websocketpp-0.8.2"
FLAGS="$FLAGS -I$DEPS/glext/include -I$DEPS/vhacd/include/vhacd -I$DEPS/tinygltf/include"
FLAGS="$FLAGS -I$DEPS/colladadom-install/include/collada -I$DEPS/colladadom-install/include/collada/1.4 -I$DEPS/libxml2-install/include/libxml2 -I$DEPS/minizip-ng-install/include -I$DEPS/minizip-ng-install/include/minizip"
FLAGS="$FLAGS -I$DEPS/SDL3-install/include -I$DEPS/freetype-install/include/freetype2"
FLAGS="$FLAGS -I$DEPS/openal-install/include -I$DEPS/freealut-install/include -I$DEPS/libogg-install/include -I$DEPS/libvorbis-install/include"
FLAGS="$FLAGS -I$DEPS/nanosvg/include -I$DEPS/hunspell-install/include"
FLAGS="$FLAGS -Wno-deprecated-declarations -Wno-unused-command-line-argument"
LIBS="${*:-llmath llcommon llxml}"
# Platform files that must never be compiled for Android:
#   llprofiler.cpp  Tracy-only; upstream excludes it when USE_TRACY=OFF
#   lldir_mac.cpp / lldir_win32.cpp  macOS/Windows LLDir implementations
#   llwindow/llkeyboard macosx/win32 + dragdrop/dxhardware: desktop
#     platform backends; Android uses the SDL3 backend (llwindowsdl.cpp,
#     llkeyboardsdl.cpp, llsdl.cpp) per upstream linux_SOURCE_FILES
#   llwindowmesaheadless.cpp  Mesa headless backend, not in the SDL build
EXCLUDE=" llprofiler.cpp lldir_mac.cpp lldir_win32.cpp llwindowmacosx.cpp llkeyboardmacosx.cpp llwindowwin32.cpp llkeyboardwin32.cpp lldragdropwin32.cpp lldxhardware.cpp llwindowmesaheadless.cpp "

compile_one() { # lib file
  lib="$1"; f="$2"; n="$(basename "$f" .cpp)"
  obj="$OUT/$lib/$n.o"
  if [ -f "$obj" ] && [ "$obj" -nt "$f" ]; then echo "OK   $lib/$n.cpp (cached)"; return 0; fi
  if $CXX $FLAGS -c "$f" -o "$obj" >"$OUT/$lib/$n.log" 2>&1; then
    echo "OK   $lib/$n.cpp"
  else
    echo "FAIL $lib/$n.cpp: $(grep -m1 'error:' "$OUT/$lib/$n.log")"
  fi
}
export CXX FLAGS OUT; export -f compile_one

total=0; results=""
for lib in $LIBS; do
  mkdir -p "$OUT/$lib"
  list=""
  for f in "$ROOT/indra/$lib"/*.cpp; do
    case "$EXCLUDE" in *" $(basename "$f") "*) continue;; esac
    list="$list$lib $f
"; total=$((total+1))
  done
  r="$(printf '%s' "$list" | xargs -P"${SL_JOBS:-$(nproc)}" -L1 bash -c 'compile_one "$@"' _)"
  echo "$r"
  results="$results
$r"
  "$BIN/llvm-ar" rcs "$OUT/lib$lib.a" "$OUT/$lib"/*.o 2>/dev/null || true
done
ok="$(printf '%s\n' "$results" | grep -c '^OK' || true)"
fail="$(printf '%s\n' "$results" | grep -c '^FAIL' || true)"
echo "arm64-v8a: $ok/$total translation units compiled, $fail failed (logs in $OUT)"
[ "$fail" -eq 0 ]
