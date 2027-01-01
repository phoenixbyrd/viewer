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
    json)            ls "$B"/libs/json/src/*.cpp;;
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
BOOST_LIBS="atomic chrono date_time filesystem url context fiber process thread random container exception program_options iostreams json"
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

# OpenSSL 1.1.1w (autobuild.xml: 1.1.1w-r4), android-arm64 target, static.
# NOTE: 1.1.1 is EOL upstream; this matches the viewer's pin for now and
# must be bumped (with curl) before any public APK release.
fetch https://www.openssl.org/source/openssl-1.1.1w.tar.gz openssl-1.1.1w.tar.gz \
  cf3098950cb4d853ad95c0841f1f9c6d3dc102dccfcacd521d93925208b76ac8
if [ ! -f openssl-install/lib/libssl.a ]; then
  [ -d openssl-1.1.1w ] || tar xzf openssl-1.1.1w.tar.gz
  cd openssl-1.1.1w
  ANDROID_NDK_HOME="$NDK" PATH="$BIN:$PATH" ./Configure android-arm64 \
    -D__ANDROID_API__="$API" no-shared no-tests \
    --prefix="$DEPS/openssl-install" --openssldir="$DEPS/openssl-install/ssl"
  ANDROID_NDK_HOME="$NDK" PATH="$BIN:$PATH" make -j"${SL_JOBS:-$(nproc)}"
  ANDROID_NDK_HOME="$NDK" PATH="$BIN:$PATH" make install_sw
  cd ..
fi
# nghttp2 1.64.0 (autobuild.xml: 1.64.0-r1), library only, static.
fetch https://github.com/nghttp2/nghttp2/releases/download/v1.64.0/nghttp2-1.64.0.tar.gz \
  nghttp2-1.64.0.tar.gz 20e73f3cf9db3f05988996ac8b3a99ed529f4565ca91a49eb0550498e10621e8
if [ ! -f nghttp2-build/lib/libnghttp2.a ]; then
  [ -d nghttp2-1.64.0 ] || tar xzf nghttp2-1.64.0.tar.gz
  cmake -S nghttp2-1.64.0 -B nghttp2-build \
    -DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" \
    -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM="android-$API" \
    -DCMAKE_BUILD_TYPE=Release -DENABLE_LIB_ONLY=ON \
    -DBUILD_STATIC_LIBS=ON -DBUILD_SHARED_LIBS=OFF -DENABLE_DOC=OFF
  cmake --build nghttp2-build -j"${SL_JOBS:-$(nproc)}"
fi
# curl 7.54.1 (autobuild.xml: v7.54.1-r4) with OpenSSL + nghttp2 (HTTP/2),
# static, library only. NOTE: 7.54.1 is from 2017 and long EOL; it matches
# the viewer's pin (secondlife/3p-curl may carry patches not in this
# tarball) and must be bumped before any public APK release. Configure
# needs nghttp2's pkg-config file on PKG_CONFIG_PATH.
fetch https://curl.se/download/curl-7.54.1.tar.gz curl-7.54.1.tar.gz \
  cd404b808b253512dafec4fed0fb2cc98370d818a7991826c3021984fc27f9d0
if [ ! -f curl-7.54.1/lib/.libs/libcurl.a ]; then
  [ -d curl-7.54.1 ] || tar xzf curl-7.54.1.tar.gz
  cd curl-7.54.1
  PKG_CONFIG_PATH="$DEPS/nghttp2-build/lib" \
  CC="$BIN/aarch64-linux-android${API}-clang" AR="$BIN/llvm-ar" \
  RANLIB="$BIN/llvm-ranlib" CFLAGS="-O2 -fPIC" \
  CPPFLAGS="-I$DEPS/openssl-install/include -I$DEPS/nghttp2-1.64.0/lib/includes -I$DEPS/nghttp2-build/lib/includes" \
  LDFLAGS="-L$DEPS/openssl-install/lib -L$DEPS/nghttp2-build/lib" \
  ./configure --host=aarch64-linux-android \
    --with-ssl="$DEPS/openssl-install" --with-nghttp2="$DEPS/nghttp2-build" \
    --enable-static --disable-shared --disable-ldap \
    --without-libidn --without-librtmp
  make -j"${SL_JOBS:-$(nproc)}" -C lib
  cd ..
fi
# websocketpp 0.8.2 (autobuild.xml: 0.8.2.24525603568), header-only,
# used by llcorehttp's llwebsocketmgr/lljsonrpcws.
fetch https://github.com/zaphoyd/websocketpp/archive/refs/tags/0.8.2.tar.gz \
  websocketpp-0.8.2.tar.gz 6ce889d85ecdc2d8fa07408d6787e7352510750daa66b5ad44aacb47bea76755
[ -d websocketpp-0.8.2/websocketpp ] || tar xzf websocketpp-0.8.2.tar.gz
# websocketpp 0.8.2 predates Boost.Asio's removal of io_service (gone in
# Boost 1.90, which the viewer pins; upstream ships a patched websocketpp
# for the same reason). Apply our own minimal compatibility rewrite to
# the extracted headers: io_service -> io_context, io_service::strand ->
# strand<io_context::executor_type>, io_service::work ->
# executor_work_guard, strand::wrap -> bind_executor, io_context::post ->
# asio::post, timer expires_from_now -> expiry()-now.
if [ ! -f websocketpp-0.8.2/.boost190-patched ]; then
  python3 - <<'PYEOF'
import pathlib
root = pathlib.Path("websocketpp-0.8.2/websocketpp")
subs = [
    ("lib::asio::io_service::strand",
     "lib::asio::strand<lib::asio::io_context::executor_type>"),
    ("lib::asio::io_service::work",
     "lib::asio::executor_work_guard<lib::asio::io_context::executor_type>"),
    ("lib::asio::io_service", "lib::asio::io_context"),
    ("new lib::asio::strand<lib::asio::io_context::executor_type>(*io_service)",
     "new lib::asio::strand<lib::asio::io_context::executor_type>(io_service->get_executor())"),
    ("new lib::asio::executor_work_guard<lib::asio::io_context::executor_type>(*m_io_service)",
     "new lib::asio::executor_work_guard<lib::asio::io_context::executor_type>(lib::asio::make_work_guard(*m_io_service))"),
    ("m_strand->wrap(", "lib::asio::bind_executor(*m_strand, "),
    ("tcon->get_strand()->wrap(", "lib::asio::bind_executor(*tcon->get_strand(), "),
    ("m_io_service->post(", "lib::asio::post(*m_io_service, "),
    ("lib::asio::socket_base::max_connections",
     "lib::asio::socket_base::max_listen_connections"),
    ("m_io_service->reset();", "m_io_service->restart();"),
    ("""        tcp::resolver::query query(host, service);
        tcp::resolver::iterator endpoint_iterator = r.resolve(query);
        tcp::resolver::iterator end;
        if (endpoint_iterator == end) {""",
     """        tcp::resolver::results_type results = r.resolve(host, service);
        if (results.empty()) {"""),
    ("        listen(*endpoint_iterator,ec);",
     "        listen(results.begin()->endpoint(),ec);"),
    ("        tcp::resolver::query query(host,port);\n", ""),
    ("m_resolver->async_resolve(\n                query,",
     "m_resolver->async_resolve(\n                host, port,"),
    ("lib::asio::ip::tcp::resolver::iterator iterator)",
     "lib::asio::ip::tcp::resolver::results_type iterator)"),
    ("""            lib::asio::ip::tcp::resolver::iterator it, end;
            for (it = iterator; it != end; ++it) {
                s << (*it).endpoint() << " ";
            }""",
     """            for (auto const & entry : iterator) {
                s << entry.endpoint() << " ";
            }"""),
    ("->expires_from_now()",
     "->expiry() - lib::asio::steady_timer::clock_type::now()"),
]
for f in root.rglob("*.hpp"):
    t = f.read_text()
    orig = t
    for a, b in subs:
        t = t.replace(a, b)
    if t != orig:
        f.write_text(t)
PYEOF
  touch websocketpp-0.8.2/.boost190-patched
fi
echo "deps ready in $DEPS (incl. openssl, nghttp2, curl, websocketpp, boost json arm64)"
