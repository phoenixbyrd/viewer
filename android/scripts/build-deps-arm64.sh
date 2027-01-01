#!/bin/bash
# Cross-compile third-party deps for Android arm64-v8a ONLY (no desktop).
# Pinned versions match autobuild.xml where upstream pins them.
# Usage: ANDROID_NDK=/path/to/ndk ./build-deps-arm64.sh [deps-dir]
set -euo pipefail
NDK="${ANDROID_NDK:?set ANDROID_NDK to NDK r28+ root}"
API="${ANDROID_API:-26}"
DEPS="${1:-$HOME/sl-android-deps}"
BIN="$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin"
mkdir -p "$DEPS" && cd "$DEPS"

fetch() { # url file sha256
  [ -f "$2" ] || curl -fL -o "$2" "$1"
  echo "$3  $2" | sha256sum -c -
}
# Boost 1.90.0 (autobuild.xml: 1.90.0-c7a9feb) - headers used so far
fetch https://archives.boost.io/release/1.90.0/source/boost_1_90_0.tar.gz boost.tar.gz \
  5e93d582aff26868d581a52ae78c7d8edf3f3064742c6e77901a1f18a437eea9
[ -d boost_1_90_0/boost ] || tar xzf boost.tar.gz boost_1_90_0/boost boost_1_90_0/libs
# GLM 1.0.1 (autobuild.xml: v1.0.1) header-only
fetch https://github.com/g-truc/glm/archive/refs/tags/1.0.1.tar.gz glm.tar.gz \
  9f3174561fd26904b23f0db5e560971cbf9b3cbda0b280f04d5c379d03bf234c
[ -d glm ] || { tar xzf glm.tar.gz glm-1.0.1/glm && mv glm-1.0.1/glm .; }
# SSE2NEON 1.8.0 (autobuild.xml: 1.8.0) header-only
[ -f sse2neon.h ] || curl -fL -o sse2neon.h \
  https://raw.githubusercontent.com/DLTcollab/sse2neon/v1.8.0/sse2neon.h
# xxHash 0.8.2 (autobuild.xml: 0.8.2) header
mkdir -p xxhash
[ -f xxhash/xxhash.h ] || curl -fL -o xxhash/xxhash.h \
  https://raw.githubusercontent.com/Cyan4973/xxHash/v0.8.2/xxhash.h
# APR 1.7.6 - built for arm64
fetch https://dlcdn.apache.org/apr/apr-1.7.6.tar.gz apr.tar.gz \
  6a10e7f7430510600af25fabf466e1df61aaae910bf1dc5d10c44a4433ccc81d
if [ ! -f apr-1.7.6/.libs/libapr-1.a ]; then
  tar xzf apr.tar.gz && cd apr-1.7.6
  CC="$BIN/aarch64-linux-android${API}-clang" AR="$BIN/llvm-ar" RANLIB="$BIN/llvm-ranlib" \
  ./configure --host=aarch64-linux-android --prefix="$DEPS/apr-install" \
    ac_cv_file__dev_zero=yes ac_cv_func_setpgrp_void=yes \
    apr_cv_process_shared_works=yes apr_cv_mutex_robust_shared=yes \
    apr_cv_tcp_nodelay_with_cork=yes ac_cv_sizeof_struct_iovec=16 \
    apr_cv_mutex_recursive=yes
  make -j4 && cd ..
fi
# APR-util 1.6.3 headers (apr_base64.h etc.)
fetch https://archive.apache.org/dist/apr/apr-util-1.6.3.tar.gz apr-util.tar.gz \
  2b74d8932703826862ca305b094eef2983c27b39d5c9414442e9976a9acf1983
[ -d apr-util-1.6.3 ] || tar xzf apr-util.tar.gz
echo "deps ready in $DEPS"

# Expat 2.6.4 (autobuild.xml: 2.6.4-r1) - built for arm64
fetch https://github.com/libexpat/libexpat/releases/download/R_2_6_4/expat-2.6.4.tar.gz expat.tar.gz \
  fd03b7172b3bd7427a3e7a812063f74754f24542429b634e0db6511b53fb2278
if [ ! -f expat-2.6.4/lib/.libs/libexpat.a ]; then
  tar xzf expat.tar.gz && cd expat-2.6.4
  CC="$BIN/aarch64-linux-android${API}-clang" AR="$BIN/llvm-ar" RANLIB="$BIN/llvm-ranlib" \
  ./configure --host=aarch64-linux-android --without-docbook --without-examples --without-tests
  make -j4 && cd ..
fi
# APR-util configure (generates apu.h) against the arm64 APR + expat above
if [ ! -f apr-util-1.6.3/include/apu.h ]; then
  cd apr-util-1.6.3
  CC="$BIN/aarch64-linux-android${API}-clang" AR="$BIN/llvm-ar" RANLIB="$BIN/llvm-ranlib" \
  ./configure --host=aarch64-linux-android --with-apr="$DEPS/apr-1.7.6" \
    --with-expat="$DEPS/expat-2.6.4/lib"
  cd ..
fi
# mikktspace headers from secondlife/3p-mikktspace (autobuild mikktspace)
[ -d mikktspace ] || { git clone -q --depth 1 https://github.com/secondlife/3p-mikktspace mikktspace-src \
  && cp -r mikktspace-src/mikktspace/include/mikktspace .; }
# meshoptimizer header (llvolume.cpp includes meshoptimizer/meshoptimizer.h)
mkdir -p meshoptimizer
[ -f meshoptimizer/meshoptimizer.h ] || curl -fL -o meshoptimizer/meshoptimizer.h \
  https://raw.githubusercontent.com/zeux/meshoptimizer/v0.24/src/meshoptimizer.h
echo "deps ready in $DEPS (incl. expat, apr-util, mikktspace, meshoptimizer)"
