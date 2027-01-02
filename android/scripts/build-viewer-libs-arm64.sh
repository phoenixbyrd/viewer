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
# Upstream indra/cmake/00-Common.cmake: add_compile_definitions(
#   GLM_FORCE_DEFAULT_ALIGNED_GENTYPES=1 GLM_ENABLE_EXPERIMENTAL=1)
FLAGS="$FLAGS -DGLM_FORCE_DEFAULT_ALIGNED_GENTYPES=1 -DGLM_ENABLE_EXPERIMENTAL=1"
# Also from 00-Common.cmake (arm64-v8a is 64-bit):
FLAGS="$FLAGS -DADDRESS_SIZE=64 -DBOOST_BIND_GLOBAL_PLACEHOLDERS -DSSE2NEON_SUPPRESS_WARNINGS=1"
for d in llcommon llmath llxml llfilesystem llmeshoptimizer llimage llimagej2coj llmessage llcorehttp llinventory llcharacter llprimitive llphysicsextensionsos llappearance llaudio llplugin llrender llwindow llui newview llwebrtc viewer_components/login; do
  FLAGS="$FLAGS -I$ROOT/indra/$d"
done
# Generated llversioninfovars.h (upstream: configure_file in
# indra/newview/CMakeLists.txt from llversioninfovars.h.in, values from
# indra/newview/VIEWER_VERSION.txt + VIEWER_CHANNEL default in
# indra/cmake/Variables.cmake). Generated into $OUT, never into the tree.
mkdir -p "$OUT/gen"
ver="$(grep -E '^[0-9]+\.[0-9]+\.[0-9]+' "$ROOT/indra/newview/VIEWER_VERSION.txt" | head -1)"
sed -e "s/@VIEWER_CHANNEL@/Second Life Test/" \
    -e "s/@VIEWER_VERSION_MAJOR@/${ver%%.*}/" \
    -e "s/@VIEWER_VERSION_MINOR@/$(echo "$ver" | cut -d. -f2)/" \
    -e "s/@VIEWER_VERSION_PATCH@/$(echo "$ver" | cut -d. -f3)/" \
    -e "s/@VIEWER_VERSION_REVISION@/0/" \
    "$ROOT/indra/newview/llversioninfovars.h.in" > "$OUT/gen/llversioninfovars.h"
FLAGS="$FLAGS -I$OUT/gen -I$ROOT/android/app/native"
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
# newview platform/dead files (per indra/newview/CMakeLists.txt):
#   llappviewermacosx.cpp  DARWIN only; Android entry is llappviewerlinux.cpp
#     (SDL3 SDL_main callbacks, same as upstream Linux)
#   llappviewerwin32.cpp / llwindebug.cpp  WINDOWS only
#   llvelopack.cpp  Velopack updater, DARWIN/WINDOWS only in CMakeLists
#   llenvadapters.cpp / llsrv.cpp / llwldaycycle.cpp
#     not in upstream viewer_SOURCE_FILES at all (dead; llsrv/llwldaycycle
#     include headers that no longer exist in the tree)
#   llcallbacklist.cpp: the newview copy is dead, but llcommon/llcallbacklist.cpp
#     IS in llcommon CMakeLists and newview references LLCallbackList —
#     exclude by lib scope below, not globally.
EXCLUDE=" llprofiler.cpp lldir_mac.cpp lldir_win32.cpp llwindowmacosx.cpp llkeyboardmacosx.cpp llwindowwin32.cpp llkeyboardwin32.cpp lldragdropwin32.cpp lldxhardware.cpp llwindowmesaheadless.cpp llappviewermacosx.cpp llappviewerwin32.cpp llwindebug.cpp llvelopack.cpp llenvadapters.cpp llsrv.cpp llwldaycycle.cpp "
# newview TUs that do not include llviewerprecompiledheaders.h first;
# compile them without the PCH so no declarations are injected.
NO_PCH=" llflycam.cpp llstartup.cpp llstatslistener.cpp llvoiceclient.cpp llvoicewebrtc.cpp llgltfloader.cpp "
export NO_PCH

compile_one() { # lib file
  lib="$1"; f="$2"; n="$(basename "$f" .cpp)"
  obj="$OUT/$lib/$n.o"
  if [ -f "$obj" ] && [ "$obj" -nt "$f" ]; then echo "OK   $lib/$n.cpp (cached)"; return 0; fi
  pch=""
  if [ "$lib" = newview ] && [ -f "$OUT/newview.pch" ]; then
    case "$NO_PCH" in *" $(basename "$f") "*) ;; *) pch="-include-pch $OUT/newview.pch";; esac
  fi
  if $CXX $FLAGS $pch -c "$f" -o "$obj" >"$OUT/$lib/$n.log" 2>&1; then
    echo "OK   $lib/$n.cpp"
  else
    echo "FAIL $lib/$n.cpp: $(grep -m1 'error:' "$OUT/$lib/$n.log")"
  fi
}
export CXX FLAGS OUT; export -f compile_one

# newview PCH: upstream builds llviewerprecompiledheaders.h as a PCH;
# without it each of the ~680 TUs reparses the whole viewer header set.
# Rebuilt every run so header edits (ours or other workstreams') are seen.
case " $LIBS " in *" newview "*)
  echo "building newview PCH..."
  $CXX $FLAGS -x c++-header "$ROOT/indra/newview/llviewerprecompiledheaders.h" \
    -o "$OUT/newview.pch" >"$OUT/newview-pch.log" 2>&1 \
    || { echo "PCH FAILED:"; grep -m5 'error:' "$OUT/newview-pch.log"; rm -f "$OUT/newview.pch"; }
  ;;
esac

total=0; results=""
for lib in $LIBS; do
  mkdir -p "$OUT/$lib"
  list=""
  # newview also has gltf/*.cpp in viewer_SOURCE_FILES; gtests/tests are
  # upstream test targets, not part of the viewer, and are not built.
  srcs="$ROOT/indra/$lib/*.cpp"
  [ "$lib" = newview ] && srcs="$srcs $ROOT/indra/newview/gltf/*.cpp"
  # viewer_components/login is the LLLogin library (lllogin.cpp)
  [ "$lib" = login ] && srcs="$ROOT/indra/viewer_components/login/*.cpp"
  for f in $srcs; do
    case "$EXCLUDE" in *" $(basename "$f") "*) continue;; esac
    # dead newview copy; llcommon's llcallbacklist.cpp is the real one
    if [ "$lib" = newview ] && [ "$(basename "$f")" = llcallbacklist.cpp ]; then continue; fi
    list="$list$lib $f
"; total=$((total+1))
  done
  r="$(printf '%s' "$list" | xargs -P"${SL_JOBS:-$(nproc)}" -L1 bash -c 'compile_one "$@"' _)"
  if [ "$lib" = newview ]; then
    # Android llwebrtc fallback (voice unavailable; see
    # android/fallbacks/FALLBACKS.md). Archived into libnewview.a so the
    # llwebrtc::* symbols llvoicewebrtc.cpp needs resolve at link time.
    if $CXX $FLAGS -c "$ROOT/android/fallbacks/llwebrtc_android.cpp" \
         -o "$OUT/newview/llwebrtc_android.o" >"$OUT/newview/llwebrtc_android.log" 2>&1; then
      r="$r
OK   newview/llwebrtc_android.cpp (android/fallbacks)"
    else
      r="$r
FAIL newview/llwebrtc_android.cpp: $(grep -m1 'error:' "$OUT/newview/llwebrtc_android.log")"
    fi
    total=$((total+1))
    # Android startup diagnostics (Downloads log, crash handler,
    # status overlay; see android/app/native/sl_android_diag.h).
    if $CXX $FLAGS -c "$ROOT/android/app/native/sl_android_diag.cpp" \
         -o "$OUT/newview/sl_android_diag.o" >"$OUT/newview/sl_android_diag.log" 2>&1; then
      r="$r
OK   newview/sl_android_diag.cpp (android/app/native)"
    else
      r="$r
FAIL newview/sl_android_diag.cpp: $(grep -m1 'error:' "$OUT/newview/sl_android_diag.log")"
    fi
    total=$((total+1))
  fi
  echo "$r"
  results="$results
$r"
  "$BIN/llvm-ar" rcs "$OUT/lib$lib.a" "$OUT/$lib"/*.o 2>/dev/null || true
done
ok="$(printf '%s\n' "$results" | grep -c '^OK' || true)"
fail="$(printf '%s\n' "$results" | grep -c '^FAIL' || true)"
echo "arm64-v8a: $ok/$total translation units compiled, $fail failed (logs in $OUT)"
[ "$fail" -eq 0 ]
