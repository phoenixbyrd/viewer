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
  CC="$BIN/aarch64-linux-android${API}-clang" CFLAGS="-O2 -fPIC" AR="$BIN/llvm-ar" RANLIB="$BIN/llvm-ranlib" \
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
  CC="$BIN/aarch64-linux-android${API}-clang" CFLAGS="-O2 -fPIC" AR="$BIN/llvm-ar" RANLIB="$BIN/llvm-ranlib" \
  ./configure --host=aarch64-linux-android --without-docbook --without-examples --without-tests
  make -j4 && cd ..
fi
# APR-util configure (generates apu.h) against the arm64 APR + expat above.
# Its autotools build expects APR's installed build/rules.mk, which the
# in-tree APR build does not provide, so compile the apr-util units the
# viewer actually references directly (apr_base64_* lives in apr-util,
# encoding/apr_base64.c; plus sha1/version for the same consumers).
if [ ! -f apr-util-1.6.3/.libs/libaprutil-1.a ]; then
  cd apr-util-1.6.3
  if [ ! -f include/apu.h ]; then
    CC="$BIN/aarch64-linux-android${API}-clang" AR="$BIN/llvm-ar" RANLIB="$BIN/llvm-ranlib" \
    ./configure --host=aarch64-linux-android --with-apr="$DEPS/apr-1.7.6" \
      --with-expat="$DEPS/expat-2.6.4/lib"
  fi
  mkdir -p .libs obj
  for f in encoding/apr_base64.c crypto/apr_sha1.c misc/apu_version.c; do
    "$BIN/aarch64-linux-android${API}-clang" -O2 -fPIC \
      -Iinclude -I"$DEPS/apr-1.7.6/include" -I"$DEPS/expat-2.6.4/lib" \
      -c "$f" -o "obj/$(basename "$f" .c).o"
  done
  "$BIN/llvm-ar" rcs .libs/libaprutil-1.a obj/*.o
  cd ..
fi
# mikktspace headers from secondlife/3p-mikktspace (autobuild mikktspace)
[ -d mikktspace ] || { git clone -q --depth 1 https://github.com/secondlife/3p-mikktspace mikktspace-src \
  && cp -r mikktspace-src/mikktspace/include/mikktspace .; }
# meshoptimizer v0.24: header + compiled lib (meshopt_* symbols).
# Tarball sha256 pinned (computed from the v0.24 GitHub tag archive).
fetch https://github.com/zeux/meshoptimizer/archive/refs/tags/v0.24.tar.gz \
  meshoptimizer.tar.gz af5f6bc410e2df9f0f80dce1f1d77ff55f53dc08c17fdc07e58367b613c27603
[ -d meshoptimizer-0.24/src ] || tar xzf meshoptimizer.tar.gz
mkdir -p meshoptimizer
cp meshoptimizer-0.24/src/meshoptimizer.h meshoptimizer/
if [ ! -f libmeshoptimizer.a ]; then
  mkdir -p meshoptimizer-obj
  for f in meshoptimizer-0.24/src/*.cpp; do
    "$BIN/aarch64-linux-android${API}-clang++" -std=c++17 -O2 -fPIC \
      -c "$f" -o "meshoptimizer-obj/$(basename "$f" .cpp).o"
  done
  "$BIN/llvm-ar" rcs libmeshoptimizer.a meshoptimizer-obj/*.o
fi

# Compiled Boost libraries for arm64-v8a, direct compilation with the NDK
# clang (no b2, no desktop build). Source lists mirror each library's
# Jamfile for the POSIX/fcontext configuration:
#  - context: fcontext only (continuation.cpp/fiber.cpp are ucontext/winfib
#    variants and do not compile in fcontext mode) + arm64 AAPCS ELF asm
#    (jump/make/ontop_arm64_aapcs_elf_gas.S)
#  - date_time: only greg_month.cpp is in the upstream Jamfile in 1.90
#  - fiber: NUMA sources excluded
#  - filesystem: BOOST_FILESYSTEM_NO_CXX20_ATOMIC_REF because NDK libc++
#    has no std::atomic_ref; uses Boost.Atomic instead
# Archives land in $DEPS/boost-arm64/libboost_<lib>.a (skip if present;
# delete an archive to rebuild that library).
B="$DEPS/boost_1_90_0"
BOUT="$DEPS/boost-arm64"; mkdir -p "$BOUT/obj"
BCXX="$BIN/aarch64-linux-android${API}-clang++"
BFLAGS="-std=c++20 -O1 -fPIC -I$B -I$B/libs/atomic/src -DBOOST_ALL_NO_LIB"
BFLAGS="$BFLAGS -DBOOST_FILESYSTEM_NO_CXX20_ATOMIC_REF"
BFLAGS="$BFLAGS -Wno-deprecated-declarations -Wno-unused-command-line-argument"
boost_srcs() { # lib -> source paths, one per line
  case "$1" in
    atomic)          echo "$B/libs/atomic/src/lock_pool.cpp";;
    chrono)          ls "$B"/libs/chrono/src/*.cpp;;
    date_time)       echo "$B/libs/date_time/src/gregorian/greg_month.cpp";;
    filesystem)      ls "$B"/libs/filesystem/src/*.cpp;;
    url)             ls "$B"/libs/url/src/*.cpp "$B"/libs/url/src/detail/*.cpp \
                       "$B"/libs/url/src/grammar/*.cpp "$B"/libs/url/src/grammar/detail/*.cpp \
                       "$B"/libs/url/src/rfc/*.cpp "$B"/libs/url/src/rfc/detail/*.cpp;;
    context)         echo "$B/libs/context/src/posix/stack_traits.cpp"
                     echo "$B/libs/context/src/fcontext.cpp";;
    fiber)           ls "$B"/libs/fiber/src/*.cpp "$B"/libs/fiber/src/algo/*.cpp;;
    process)         ls "$B/libs/process/src/environment.cpp" "$B/libs/process/src/error.cpp" \
                       "$B/libs/process/src/pid.cpp" "$B/libs/process/src/shell.cpp" \
                       "$B/libs/process/src/detail/environment_posix.cpp" \
                       "$B/libs/process/src/detail/last_error.cpp" \
                       "$B/libs/process/src/detail/throw_error.cpp" \
                       "$B/libs/process/src/detail/utf8.cpp" \
                       "$B/libs/process/src/posix/close_handles.cpp" \
                       "$B"/libs/process/src/ext/*.cpp;;
    thread)          ls "$B"/libs/thread/src/pthread/*.cpp "$B/libs/thread/src/future.cpp";;
    random)          echo "$B/libs/random/src/random_device.cpp";;
    container)       ls "$B"/libs/container/src/*.cpp;;
    exception)       echo "$B/libs/exception/src/clone_current_exception_non_intrusive.cpp";;
    program_options) ls "$B/libs/program_options/src/cmdline.cpp" \
                       "$B/libs/program_options/src/config_file.cpp" \
                       "$B/libs/program_options/src/convert.cpp" \
                       "$B/libs/program_options/src/options_description.cpp" \
                       "$B/libs/program_options/src/parsers.cpp" \
                       "$B/libs/program_options/src/positional_options.cpp" \
                       "$B/libs/program_options/src/split.cpp" \
                       "$B/libs/program_options/src/utf8_codecvt_facet.cpp" \
                       "$B/libs/program_options/src/value_semantic.cpp" \
                       "$B/libs/program_options/src/variables_map.cpp";;
    iostreams)       ls "$B/libs/iostreams/src/file_descriptor.cpp" \
                       "$B/libs/iostreams/src/gzip.cpp" \
                       "$B/libs/iostreams/src/mapped_file.cpp" \
                       "$B/libs/iostreams/src/zlib.cpp";;
  esac
}
boost_one() { # lib src
  name="$(echo "$2" | sed "s|$B/libs/$1/src/||; s|/|_|g; s|\.cpp$||")"
  obj="$BOUT/obj/$1__$name.o"
  if $BCXX $BFLAGS -c "$2" -o "$obj" >"$obj.log" 2>&1; then
    echo "OK boost_$1/$name"
  else
    echo "FAIL boost_$1/$name: $(grep -m1 'error:' "$obj.log")"
  fi
}
export B BOUT BCXX BFLAGS; export -f boost_one
BOOST_LIBS="atomic chrono date_time filesystem url context fiber process thread random container exception program_options iostreams"
for lib in $BOOST_LIBS; do
  [ -f "$BOUT/libboost_$lib.a" ] && continue
  echo "building libboost_$lib.a (arm64-v8a)"
  boost_srcs "$lib" | sed "s|^|$lib |" \
    | xargs -P"${SL_JOBS:-$(nproc)}" -L1 bash -c 'boost_one "$@"' _ | sort
  if [ "$lib" = context ]; then
    for a in jump make ontop; do
      "$BIN/aarch64-linux-android${API}-clang" -c \
        "$B/libs/context/src/asm/${a}_arm64_aapcs_elf_gas.S" \
        -o "$BOUT/obj/context__${a}_fcontext.o"
    done
  fi
  "$BIN/llvm-ar" rcs "$BOUT/libboost_$lib.a" "$BOUT/obj/${lib}__"*.o
done
# libpng 1.6.53 (autobuild.xml libpng v1.6.53) + libjpeg-turbo 3.0.4
# (autobuild.xml libjpeg-turbo v3.0.4-r1), built arm64 for llimage.
# Tarball sha256 pinned (computed from the upstream release archives).
fetch https://github.com/pnggroup/libpng/archive/refs/tags/v1.6.53.tar.gz \
  libpng-1.6.53.tar.gz b20cee717e11416d2f96ccc7d184f63730ca8cb2f03bfd0c4ed77fbc909c0bff
if [ ! -f libpng-1.6.53/.libs/libpng16.a ]; then
  tar xzf libpng-1.6.53.tar.gz && cd libpng-1.6.53
  CC="$BIN/aarch64-linux-android${API}-clang" CFLAGS="-O2 -fPIC" \
  AR="$BIN/llvm-ar" RANLIB="$BIN/llvm-ranlib" \
  ./configure --host=aarch64-linux-android --enable-static --disable-shared
  make -j"${SL_JOBS:-$(nproc)}" && cd ..
fi
fetch https://github.com/libjpeg-turbo/libjpeg-turbo/releases/download/3.0.4/libjpeg-turbo-3.0.4.tar.gz \
  libjpeg-turbo-3.0.4.tar.gz 99130559e7d62e8d695f2c0eaeef912c5828d5b84a0537dcb24c9678c9d5b76b
if [ ! -f libjpeg-turbo-build/libjpeg.a ]; then
  [ -d libjpeg-turbo-3.0.4 ] || tar xzf libjpeg-turbo-3.0.4.tar.gz
  cmake -S libjpeg-turbo-3.0.4 -B libjpeg-turbo-build \
    -DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" \
    -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM="android-$API" \
    -DCMAKE_BUILD_TYPE=Release -DENABLE_SHARED=OFF -DENABLE_STATIC=ON \
    -DWITH_TURBOJPEG=OFF -DWITH_JPEG8=ON
  cmake --build libjpeg-turbo-build -j"${SL_JOBS:-$(nproc)}"
fi
# OpenJPEG 2.5.4 (autobuild.xml openjpeg v2.5.4-r1) for llimagej2coj,
# the open-source JPEG2000 fallback (Kakadu/llkdu is proprietary).
fetch https://github.com/uclouvain/openjpeg/archive/refs/tags/v2.5.4.tar.gz \
  openjpeg-2.5.4.tar.gz a695fbe19c0165f295a8531b1e4e855cd94d0875d2f88ec4b61080677e27188a
if [ ! -f openjpeg-build/bin/libopenjp2.a ]; then
  [ -d openjpeg-2.5.4 ] || tar xzf openjpeg-2.5.4.tar.gz
  cmake -S openjpeg-2.5.4 -B openjpeg-build \
    -DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" \
    -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM="android-$API" \
    -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF \
    -DBUILD_CODEC=OFF -DBUILD_TESTING=OFF
  cmake --build openjpeg-build -j"${SL_JOBS:-$(nproc)}"
fi
echo "deps ready in $DEPS (incl. expat, apr-util, mikktspace, meshoptimizer, compiled Boost, libpng, libjpeg-turbo, openjpeg arm64)"
