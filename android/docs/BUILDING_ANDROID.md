# Building for Android

## Today: mobile modules only

Prerequisites: a C++17 compiler for host tests; Android NDK 28.2 for the
arm64-v8a cross-compile.

```sh
# Host tests
g++ -std=c++17 -Wall -Wextra -O2 -o /tmp/test_mobile \
  android/mobile/tests/test_mobile.cpp android/mobile/llmobilelayout.cpp \
  android/mobile/llmobiletouch.cpp android/mobile/llmobilegraphics.cpp
/tmp/test_mobile

# Or via CMake
cmake -S android/mobile -B /tmp/llmobile-build -DLLMOBILE_BUILD_TESTS=ON
cmake --build /tmp/llmobile-build && ctest --test-dir /tmp/llmobile-build

# arm64-v8a cross-compile (NDK clang, API 26+)
$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin/clang++ \
  --target=aarch64-linux-android26 -std=c++17 -O2 -fPIC -shared \
  -o libllmobile.so android/mobile/llmobilelayout.cpp \
  android/mobile/llmobiletouch.cpp android/mobile/llmobilegraphics.cpp
```

## Not yet: the viewer / APK

There is no Android viewer build or APK. Upstream has zero Android
support and ~40 third-party libraries exist only as desktop autobuild
packages (see `../../ANDROID_PORT_AUDIT.md` §6 for the ranked blockers).
The build becomes possible in stages:

1. Cross-compile the core dependency set for arm64-v8a (boost, curl,
   OpenSSL, expat, FreeType, libpng, libjpeg-turbo, OpenJPEG, SDL3,
   OpenAL Soft, …) and register them as autobuild packages or CMake
   `find_package` targets behind `ANDROID` conditions.
2. Add the `ANDROID` platform to `indra/cmake/Variables.cmake` /
   `00-Common.cmake` (additive; desktop paths unchanged) and an NDK
   CMake toolchain preset (`-DCMAKE_TOOLCHAIN_FILE=$NDK/build/cmake/
   android.toolchain.cmake -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=
   android-26`).
3. SDL3-Android `LLWindow` backend + EGL/GLES3 context; GLSL ES 3.00
   shader path in `llshadermgr.cpp` (class1 first).
4. Gradle/Android project packaging the native library + assets into an
   APK; CI job added to `android/ci/android.yml` at that point — not
   before a genuine build exists.
