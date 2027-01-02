# Second Life Viewer — Android Port Audit

Branch: `android/mobile-port` (fork of `secondlife/viewer`, base `develop`
@ `c52f3f03fe68781f0bf45573faeffe91015af124`, viewer version 26.5.0 per
`indra/newview/VIEWER_VERSION.txt`).

This audit is evidence-based: every claim below was checked against the
tree at that commit. Numbers are from the actual source, not estimates.

## Headline findings

- **Zero Android support exists.** `grep -ri android` over `indra/cmake`,
  `indra/CMakeLists.txt`, and all C++ sources (`__ANDROID__`/`ANDROID`)
  returns nothing. `autobuild.xml` contains 0 occurrences of "android";
  its only platforms are `windows64` (73 package entries), `darwin64` (74),
  and `linux64` (64). No third-party package has an Android/arm64 build.
- **Scale:** 3,003 C/C++/ObjC/shader files, **1,239,957 lines** under
  `indra/`. Largest: `newview` 745,091 LOC / 1,654 files, `llui` 98,965,
  `llcommon` 97,196, `llmessage` 63,735, `llmath` 34,983, `llrender`
  27,634, `llwindow` 25,457.
- **Desktop OpenGL, not ES.** 682 direct `gl*()` call sites (150 distinct
  functions); most rendering goes through `llrender` (`llgl.cpp`,
  `llvertexbuffer.cpp`, `llrendertarget.cpp`). Shaders (219 `.glsl` files
  under `indra/newview/app_settings/shaders/{class1,class2,class3}`) get a
  desktop `#version` injected by `indra/llrender/llshadermgr.cpp`:
  **420 / 400 / 330 / 150 / 140** depending on capability. Android offers
  OpenGL ES 3.0/3.1/3.2 (GLSL ES 3.00/3.10/3.20) — every shader needs a
  GLSL ES path, and desktop-only features in use include
  `glPolygonMode` (39 sites, no ES equivalent), `glLogicOp`,
  `glGetTexImage` (7), multisample renderbuffers, and compute dispatch
  (`glDispatchCompute`/`glMemoryBarrier`, ES 3.1+ only).
- **No touch input anywhere.** `LLView` (`indra/llui/llview.h`) exposes
  only `handleMouseDown/handleHover/handleScrollWheel/handleKey`. The only
  "touch" in `llwindow` is a gamepad touchpad button enum. A multitouch
  layer must be built new (started in `android/mobile/`, see below).
- **SDL3 is the one bright spot.** Linux already has an SDL window backend
  (`indra/llwindow/llwindowsdl.cpp`, `llsdl.cpp`, `llkeyboardsdl.cpp`;
  `indra/cmake/SDL3.cmake`, `USE_SDL_WINDOW`). SDL3 itself supports
  Android, so the window/input/event backend has a credible path — but
  the autobuild SDL3 package ships no Android build, and the SDL backend
  currently assumes a desktop GL context and mouse/keyboard.

## 1. Current architecture

- **Startup/lifecycle:** per-OS app classes — `LLAppViewerWin32`
  (`wWinMain`, `llappviewerwin32.cpp`), `LLAppViewerMacOSX` (`main`,
  `llappviewermacosx.cpp`), `LLAppViewerLinux` (`llappviewerlinux.cpp`,
  includes `SDL3/SDL_main.h`, pumps a GLib main context). Shared logic in
  `LLAppViewer` (`llappviewer.cpp`) and the startup state machine in
  `llstartup.cpp`. There is no pause/resume/surface-loss concept: the
  process owns its window for its whole life.
- **Windowing/GL context:** `indra/llwindow/` has Win32, macOS (ObjC),
  SDL, headless, and Mesa-headless backends behind `LLWindow`
  (`llwindow.h`) + `LLWindowCallbacks`. GL headers are selected in
  `indra/llrender/llglheaders.h`: `GL/glcorearb.h` (+ `wglext.h`/`glx.h`/
  EGL for Wayland) on Windows/Linux/SDL, `<OpenGL/gl3.h>` on macOS.
  Function pointers are loaded manually (`LL_GL_FUNC_POINTER`).
- **Input:** `LLKeyboard` per-OS subclasses, `LLMouseHandler`,
  `LLGameControl` (gamepads), NDOF/SpaceNavigator via
  `LLViewerJoystick` (`llviewerjoystick.cpp`, DirectInput on Windows).
- **Camera/agent:** `LLAgent` (`llagent.h`: `moveAt/moveLeft/moveUp`
  taking discrete `S32` direction, `setFlying/toggleFlying`, `sitDown/
  standUp`, `setRunning/clearRunning`, `sendWalkRun`), `LLAgentCamera`
  (`llagentcamera.h`: `changeCameraToMouselook/ThirdPerson/Follow`,
  `resetCamera`, `cameraOrbitAround/Over/In`, `cameraZoomIn(factor)`,
  `setCameraZoomFraction`, `handleScrollWheel`), `LLViewerJoystick`
  analog paths (`agentPush/agentSlide/agentFly(F32)`, `agentJump`,
  `agentYaw/agentPitch`) — the natural sink for a virtual joystick.
- **UI:** `llui` (233 files) — `LLView`/`LLPanel`/`LLFloater`/
  `LLFloaterReg`, XUI XML layouts: **4,946 XML files** under
  `indra/newview/skins/` (540 in `default/xui/en` alone), all laid out in
  absolute desktop pixels for mouse hover/click. `llfloaterimcontainer`,
  `llfloaterimnearbychat`, `llinventorypanel`, `llappearancemgr`,
  `llagentwearables`, world map, etc. are desktop floaters.
- **Login/auth:** `llloginhandler.cpp`, `lllogininstance.cpp`, startup
  state machine in `llstartup.cpp`; credentials handled in-viewer (no
  platform keychain abstraction found for Android to plug into).
- **Chat/IM:** `llfloaterimcontainer/llfloaterimsession/
  llfloaterimnearbychat`, `llchathistory`, `groupchatlistener` — logic is
  platform-neutral; presentation is floater-based.
- **Voice:** WebRTC-based (`indra/llwebrtc/`, `llvoicewebrtc_*` in
  newview; no Vivox). The `webrtc` autobuild package has no Android
  build; WebRTC upstream does support Android, so this is a rebuild, not
  a rewrite.
- **Embedded browser/media:** CEF via Dullahan (`dullahan` autobuild
  package, CEF 139; `indra/media_plugins/cef/`), plus GStreamer and
  libVLC media plugins, all loaded as separate plugin processes
  (`indra/llplugin/`). CEF has no Android build in this form; Android
  WebView is the replacement path. Plugin-process architecture itself
  does not map to Android's app sandbox.
- **Audio:** OpenAL (`llaudioengine_openal.cpp`) + Vorbis; `openal`
  autobuild package is desktop-only. OpenAL Soft does build for Android.
- **Textures/mesh:** `llimage` + OpenJPEG (`llimagej2coj`) and
  proprietary KDU (`llkdu`, `kdu` package) for JPEG2000; mesh via
  `llmeshrepository.cpp`, meshoptimizer, mikktspace, tinyglTF.
- **Networking:** `llmessage` (UDP circuit protocol: `llcircuit.cpp`,
  `LLMessageSystem`), `llcorehttp` over libcurl/nghttp2/OpenSSL. Logic is
  portable; the prebuilt libraries are not.
- **Physics:** Havok (`havok-source` package, proprietary, desktop
  binaries via private release assets) + `llphysicsextensionsos`.
  Havok on Android arm64 is a licensing/build question for Linden Lab,
  not something a fork can produce.
- **Crash reporting / extras:** BugSplat, Discord SDK, Velopack updater,
  NVAPI, OpenXR, Tracy — all desktop-only autobuild packages.
- **SIMD:** x86 intrinsics in 13 files (`llmath/llsimdmath.h`,
  `llvector4a`, `llmatrix4a`, …) but `indra/cmake/SSE2NEON.cmake` and
  NEON paths in `llmemory.h`/`llsimdmath.h` already exist (macOS arm64),
  so arm64 math is largely solved.
- **Build:** CMake driven by autobuild prebuilt packages
  (`autobuild.xml`, `indra/cmake/Prebuilt.cmake`,
  `FindAutobuild.cmake`); platform selection in
  `indra/cmake/Variables.cmake` knows only Windows/Linux/Darwin
  (`CMAKE_SYSTEM_NAME` matches). Platform ifdefs in sources:
  `LL_WINDOWS` 515 occurrences/173 files, `LL_DARWIN` 229/94,
  `LL_LINUX` 138/60. CI (`.github/workflows/build.yaml`) builds
  Linux/Windows/macOS via autobuild; no Android job.

## 2. Android compatibility problems

1. No Android platform in CMake (`Variables.cmake`, `00-Common.cmake`),
   no NDK toolchain integration, no APK packaging.
2. No Android builds of ~40 autobuild packages (boost, curl, openssl,
   nghttp2, expat, freetype, libpng, libjpeg-turbo, openjpeg, SDL3,
   openal, ogg_vorbis, hunspell, libxml2, glm, meshoptimizer, …).
3. Desktop OpenGL 3.3–4.2 + GLSL 140–420 vs OpenGL ES 3.x / GLSL ES;
   `glPolygonMode` and other desktop-only calls; deferred renderer
   (class2/class3 shaders, SMAA, CAS, reflection probes) assumes desktop
   GPU budgets.
4. CEF/Dullahan + plugin-process media architecture cannot run as-is.
5. Havok and KDU are proprietary desktop binaries.
6. Window/lifecycle model assumes a permanent desktop window, mouse
   hover, keyboard; no surface destroy/recreate, pause/resume, back
   button, IME, cutout, or density handling.
7. XUI layouts are absolute-pixel desktop floaters (4,946 XML files);
   unusable at phone size/touch targets without a new presentation layer.
8. Filesystem assumptions (install dir, user dir, cache) need scoped
   storage mapping; credential storage needs Android Keystore.
9. BugSplat/Discord/Velopack/NVAPI/OpenXR have no Android equivalents in
   tree (each needs removal-behind-abstraction or replacement).

## 3. Required platform-specific implementations

- `LLWindow` Android backend (via SDL3-Android or direct
  `ANativeWindow`+EGL), surface lifecycle, EGL context creation with
  ES 3.x, density/cutout/inset reporting.
- `LLAppViewerAndroid` lifecycle: pause rendering on background, GL
  resource invalidation/recreation on surface loss, session preservation,
  audio focus, network-change handling.
- Touch input layer feeding existing agent/camera/picking APIs
  (started: `android/mobile/llmobiletouch.*`).
- Responsive mobile presentation layer over existing systems
  (started: `android/mobile/llmobilelayout.*`; design in
  `android/docs/MOBILE_UI_DESIGN.md`).
- WebView-backed media/browser replacement behind the existing
  `LLViewerMedia`/`llplugin` interfaces, or a documented no-browser mode.
- Android filesystem paths (app-specific storage), Keystore-backed
  credential storage, scoped-storage-safe cache.
- OpenAL Soft Android audio backend (existing `llaudio` OpenAL code).

## 4. Dependencies requiring replacement or adaptation

| Dependency | Android status | Path |
|---|---|---|
| SDL3 | Supports Android upstream; no autobuild pkg | Build SDL3 for arm64-v8a, use SDL window backend |
| boost/curl/openssl/nghttp2/expat/freetype/png/jpeg/openjpeg/hunspell/libxml2/glm/meshoptimizer/mikktspace/tinygltf/xxhash/zlib-ng/minizip-ng/archive/apr | All build for Android upstream | Cross-compile each for arm64-v8a (the bulk of Phase 2) |
| OpenAL / ogg_vorbis | OpenAL Soft supports Android | Cross-compile |
| WebRTC (voice) | Supports Android upstream | Cross-compile (large) |
| Dullahan/CEF | No Android form here | Replace with Android WebView behind media interface |
| GStreamer/libVLC plugins | Plugin-process model incompatible | Replace with MediaPlayer/ExoPlayer-style backend or drop behind abstraction |
| Havok | Proprietary, desktop binaries | **Blocker** — needs Linden Lab Android build or physics-extensions-only fallback |
| KDU (JPEG2000) | Proprietary | Fall back to OpenJPEG path (`llimagej2coj` exists) |
| BugSplat | Desktop crash reporting | Replace (e.g. native crash capture) or disable on Android |
| Discord SDK / Velopack / NVAPI / OpenXR / Tracy / libndofdev | Desktop-only | Compile out behind platform conditions on Android |

## 5. Proposed Android architecture

- Keep the C++ viewer core; add an isolated `android/` tree (this branch)
  containing: Gradle/CMake Android project, the mobile presentation +
  touch modules (`android/mobile/`), and platform glue. Desktop build
  files change only additively behind `ANDROID` CMake conditions.
- Window/input/events via SDL3-Android reusing `llwindowsdl.cpp` where
  possible; EGL/GLES3 context; shader manager gains a GLSL ES 3.00 path
  with class1 shaders first (forward renderer), deferred features gated
  by graphics presets (`android/mobile/llmobilegraphics.*`).
- Mobile UI is a presentation layer over existing systems (chat,
  inventory, people, map, appearance), not a rewrite of them; navigation
  World/People/Chat/Inventory/Profile with bottom bar (compact portrait)
  or rail (landscape/tablet).
- Touch controls map onto `LLViewerJoystick::agentPush/agentSlide`,
  `LLAgent` run/fly/sit, `LLAgentCamera` orbit/zoom, and existing
  picking (`LLToolObjPicker`) — no parallel movement system.

## 6. Build blockers (ranked)

1. **~40 third-party libraries have no Android builds** — each must be
   cross-compiled for arm64-v8a and wired into autobuild/CMake. This is
   the critical path; nothing links until the core set (boost, curl,
   openssl, expat, freetype, png/jpeg, SDL3, OpenAL) exists.
2. **Desktop GL → GLES + 219 shaders → GLSL ES.** Mechanical in places,
   but the deferred pipeline (SMAA/CAS/probes/shadows) needs real
   rework and phone-GPU budgeting.
3. **Havok** (proprietary) — cannot be produced by this fork.
4. **CEF/Dullahan media** — replacement required (WebView).
5. **Lifecycle/surface model** — viewer assumes permanent window/GL
   context; Android destroys surfaces routinely.
6. **XUI desktop UI** — 4,946 layout files; mobile presentation layer is
   a large surface even reusing all logic underneath.

## 7. Implementation roadmap

1. ✅ Audit (this document). ✅ Fork + `android/mobile-port` branch.
2. ✅ Portable mobile modules with host tests: responsive layout
   manager, multitouch controller (joystick/camera/pinch/tap/long-press/
   contextual actions), graphics presets mapped to real settings
   (`android/mobile/`, 68 host checks passing; arm64-v8a cross-compile
   verified with NDK 28.2 — these modules only, **not** the viewer).
3. Cross-compile core dependencies for arm64-v8a; add `ANDROID` platform
   to CMake; get `llcommon`/`llmath`/`llmessage` compiling.
4. SDL3-Android window backend + EGL/GLES3 context + GLSL ES shader path
   (class1 first); first pixels.
5. Lifecycle (pause/resume/surface loss), filesystem, Keystore creds.
6. Login → world entry on device; touch controls wired to agent/camera.
7. Mobile presentation for chat/inventory/people/map/appearance/settings.
8. Media replacement (WebView), voice (WebRTC Android), audio focus.
9. Graphics presets wired + thermal/memory behavior; QA on phones/tablets.

**Honest status:** there is no Android APK of the viewer yet, and none
can exist until roadmap steps 3–4 land. Anything claiming otherwise
would be a shell, which this port explicitly refuses to ship.

---

## Addendum 2027-01-01: first upstream code compiled for Android arm64

Constraint (James): **Android only — no desktop target is built.**
Desktop preservation is by construction (Android-isolated guards and
additive files), verified by diff inspection, not desktop compilation.

Toolchain: NDK 28.2.13676358, `aarch64-linux-android26-clang++`,
`-std=c++20 -O1 -DLL_LINUX=1 -DLL_ANDROID=1 -DANDROID -DLL_USESYSTEMLIBS=1`.
Deps (pinned in `android/scripts/build-deps-arm64.sh`, versions matching
`autobuild.xml`): Boost 1.90.0 headers, GLM 1.0.1, SSE2NEON 1.8.0,
xxHash 0.8.2, APR 1.7.6 (built arm64), APR-util 1.6.3 (configured arm64),
Expat 2.6.4 (built arm64), mikktspace (secondlife/3p-mikktspace),
meshoptimizer header. Reproduce with
`android/scripts/build-viewer-libs-arm64.sh`.

Verified results (ELF64 AArch64 objects, archived):
- **llmath: 31/31** translation units compile.
- **llcommon: 95/96** — only `llprofiler.cpp` excluded; it is Tracy-only
  and upstream itself excludes it when `USE_TRACY=OFF`.
- **llxml: 4/4**.
- `android/mobile/` modules also compile arm64 alongside.
- Archives: libllcommon.a 11 MB, libllmath.a 1.6 MB, libllxml.a 1.1 MB.

Android-isolated source fixes (2 files, +10 lines, desktop untouched):
- `llcommon/llthread.cpp`: bionic has no `pthread_cancel()` — guarded
  under `#elif defined(ANDROID)` (thread already asked to stop).
- `llcommon/llsys.cpp`: `<gnu/libc-version.h>`/`gnu_get_libc_version()`
  are glibc-only — guarded under `#ifndef/#ifdef ANDROID`.

Link status: not yet linkable into a `.so`. (1) Objects above were built
without `-fPIC` (script now passes it; relocations
`R_AARCH64_ADR_PREL_PG_HI21` prove the need). (2) 571 external undefined
symbols remain, dominated by compiled Boost libraries not yet built for
arm64 (fiber/context, process, filesystem, url, regex) plus libc/libc++,
APR, Expat, zlib. Building those Boost libs is the next step.

Still blocking a viewer APK, ranked: compiled Boost libs → remaining
~35 third-party libs (curl/OpenSSL/SDL3/OpenAL/FreeType/…) → llwindow/
llrender desktop-GL→GLES + 219 shaders → CEF→WebView, Havok/KDU
proprietary → lifecycle/surface model → mobile screens. No APK exists;
nothing has run on a phone.

---

## Addendum 2027-01-01 (2): core .so links for arm64-v8a

Android only — no desktop target was built. James approved proceeding
despite the execution-risk check and said "Yes build".

Compiled Boost libraries now exist for arm64-v8a, built by direct NDK
clang compilation in `android/scripts/build-deps-arm64.sh` (pinned
Boost 1.90.0 tarball, sha256-verified; source lists mirror each
library's Jamfile for the POSIX/fcontext configuration). 14 libraries,
146 archive members: atomic, chrono, container, context, date_time,
exception, fiber, filesystem, iostreams, process, program_options,
random, thread, url. Boost.Context uses the arm64 AAPCS ELF assembly
(`jump/make/ontop_arm64_aapcs_elf_gas.S`, verified ELF64 AArch64;
`jump_fcontext`/`make_fcontext`/`ontop_fcontext` exported).
`continuation.cpp`/`fiber.cpp` are ucontext/winfib variants and are
excluded in fcontext mode, as upstream's Jamfile does. Boost.Filesystem
needs `BOOST_FILESYSTEM_NO_CXX20_ATOMIC_REF` (NDK libc++ has no
`std::atomic_ref`). Boost.Regex 1.90 is header-only; no archive needed.
APR/Expat are now built `-fPIC`; APR-util units the viewer references
(`encoding/apr_base64.c`, sha1, version) are compiled directly because
apr-util's autotools build expects APR's installed `build/rules.mk`.
meshoptimizer v0.24 is compiled (not just the header), as are
libpng 1.6.53, libjpeg-turbo 3.0.4 and OpenJPEG 2.5.4 (versions
matching `autobuild.xml`, tarballs sha256-pinned in the script).

Upstream viewer libraries compiling for arm64-v8a (NDK 28.2,
`aarch64-linux-android26`, C++20, `-fPIC`; reproduce with
`android/scripts/build-viewer-libs-arm64.sh`, now parallel with
object caching):

- llmath 31/31, llcommon 95/96 (Tracy-only `llprofiler.cpp` excluded),
  llxml 4/4, **llfilesystem 6/6, llmeshoptimizer 1/1, llimage 11/11,
  llimagej2coj 1/1** — 149 upstream translation units, plus
  `android/mobile/`.
- One more Android-isolated fix: `llfilesystem/lldir_linux.cpp`
  `countFilesInDir` uses dirent+fnmatch under `ANDROID` (bionic has no
  `glob()`/`globfree()`); desktop path unchanged.

**Link verified** (`android/scripts/link-core-arm64.sh`): the seven
viewer libraries + mobile modules (whole-archive, so every TU is
audited) + compiled Boost + APR/APR-util + Expat + meshoptimizer +
libpng + libjpeg-turbo + OpenJPEG link into `libslcore.so` —
ELF64 AArch64, 12 MB, with `-Wl,--no-undefined`. Its 591 undefined
symbols are all Android system imports (libc/libc++_shared/libm/libdl/
liblog/libz, the `NEEDED` set); zero `boost::`, `LL*`, `apr_*`, `XML_*`
or `meshopt_*` symbols remain unresolved. The previous 571-symbol
blocker is closed for this core set.

Next probe: `llmessage` (73 TUs) — 16 objects compiled in a timed
probe before the missing `curl/curl.h` stopped the rest; it needs
curl + OpenSSL (+ nghttp2) cross-compiled next, then llcorehttp.
After that, ranked blockers are unchanged: remaining third-party libs
(SDL3/OpenAL/FreeType/…), llwindow/llrender desktop-GL→GLES + 219
shaders, CEF→WebView, Havok/KDU proprietary, lifecycle/surface model,
mobile screens, then an APK. No APK exists; nothing has run on a phone.

---

## Addendum 2027-01-01 (3): curl/OpenSSL, llmessage + llcorehttp link

Android only — no desktop target was built. James: "Yes, keep building —
curl/OpenSSL, then llmessage and llcorehttp."

New third-party deps cross-compiled for arm64-v8a in
`android/scripts/build-deps-arm64.sh` (pinned tarballs, sha256-verified,
versions matching `autobuild.xml`): OpenSSL 1.1.1w (`android-arm64`
Configure target, static libssl/libcrypto), nghttp2 1.64.0 (CMake,
library-only static), curl 7.54.1 (static, OpenSSL + nghttp2 so HTTP/2
is enabled; configure needs nghttp2's pkg-config file on
`PKG_CONFIG_PATH`), websocketpp 0.8.2 (header-only), and compiled
Boost.JSON (15th compiled Boost library; llcorehttp/llmessage use
`boost::json`). All archives verified ELF64 AArch64.

**Security note:** curl 7.54.1 (2017) and OpenSSL 1.1.1w are both EOL;
they match the viewer's current autobuild pins (secondlife/3p-curl may
carry patches not in the stock tarball). They must be bumped to
maintained versions before any public APK release — recorded here so
the pin-matching does not silently become the shipping choice.

websocketpp 0.8.2 predates Boost.Asio's removal of `io_service` (gone
in Boost 1.90, which the viewer pins). `build-deps-arm64.sh` applies
our own minimal compatibility rewrite to the extracted headers:
io_service→io_context, io_service::strand→strand<executor_type>,
io_service::work→executor_work_guard, strand::wrap→bind_executor,
io_context::post→asio::post, expires_from_now→expiry()-now,
socket_base::max_connections→max_listen_connections, reset→restart,
and resolver query/iterator→results_type. One Android-isolated viewer
fix: `llcorehttp/_thread.h` `HttpThread::cancel()` guards
`pthread_cancel` under ANDROID (bionic has none), same pattern as
llcommon.

Upstream viewer libraries now compiling for arm64-v8a (NDK 28.2,
C++20, `-fPIC`): previous 149 TUs plus **llmessage 73/73,
llcorehttp 24/24, llinventory 17/17, llcharacter 19/19** — 282
upstream translation units across 11 libraries, plus `android/mobile/`.

**Link verified** (`android/scripts/link-core-arm64.sh`): all 11 viewer
libraries + mobile modules (whole-archive) + compiled Boost (15) +
APR/APR-util + Expat + meshoptimizer + libpng + libjpeg-turbo +
OpenJPEG + curl + OpenSSL + nghttp2 link into `libslcore.so` —
ELF64 AArch64, 23 MB, `-Wl,--no-undefined`. Its 667 undefined symbols
are all Android system imports (libc/libc++_shared/libm/libdl/liblog/
libz, the NEEDED set); no `LL*`, `boost::`, `curl_*`, `SSL_*`,
`nghttp2_*` symbols remain. Before the websocketpp rewrite the only
undefined symbols were 12 `LLWebsocketMgr::*` from the one
uncompilable TU; that gap is closed.

Next probe in dependency order: llprimitive (15 TUs; needs llcharacter,
now done). Ranked blockers after that: remaining third-party libs
(SDL3/OpenAL/FreeType/vorbis/…), llwindow/llrender desktop-GL→GLES +
219 shaders, llui/newview, CEF→WebView, Havok/KDU proprietary,
lifecycle/surface model, mobile screens, then an APK. No APK exists;
nothing has run on a phone.

---

## Addendum 2027-01-01 (4): llprimitive + next libraries/deps

Android only — no desktop target was built. James: "Yes, keep building
— llprimitive and the next libraries/deps."

Toolchain incident, recorded for reproducibility: the installed NDK's
`clang-19` binary vanished mid-session (dangling symlink, wrapper exit
127) and /tmp is a 512M tmpfs that filled during the re-download. A
fresh NDK r28c (same revision 28.2.13676358, clang 19.0.1) was
downloaded from dl.google.com (sha256
dfb20d396df28ca02a8c708314b814a4d961dc9074f9a161932746f815aa552f) and
used for everything below. Scripts take ANDROID_NDK from the
environment, so this changes no committed configuration.

New third-party deps in `android/scripts/build-deps-arm64.sh` (pinned,
sha256-verified, versions matching `autobuild.xml`):
- Header/source "common" autobuild packages, exact upstream archives:
  glext 2025.10.27 (desktop-GL declaration headers), vhacd 4.1.0-r2,
  tinygltf 2.9.3-r1 (bundled nlohmann json + stb). nanosvg headers
  pinned to an upstream commit (implementation TU is
  llrender/llfontfreetypesvg.cpp).
- libxml2 2.13.9 static (iconv off — bionic has no libiconv; zlib from
  NDK sysroot), minizip-ng 4.0.7 static (compat unzip.h API on,
  optional codecs off), colladadom 2.3.0-r11 COLLADA 1.4 direct-compiled
  (206 TUs: src/dae + LIBXML/STLDatabase/stdErr modules + src/1.4/dom,
  DOM_INCLUDE_LIBXML) into libcollada14dom.a, hunspell 1.7.2 static
  direct-compiled, compiled Boost.Regex (16th compiled Boost library;
  lldaeloader includes boost/regex.hpp).
- SDL3 3.2.24 static (official Android CMake support; runtime still
  needs SDL's Java shim org.libsdl.app.SDLActivity in the eventual
  APK), FreeType 2.13.3 static, libogg 1.3.5 + libvorbis 1.3.7 static,
  OpenAL Soft 1.24.2 static with the OpenSL backend (1.24.2 has no
  native AAudio; Oboe is external; OpenSL is dlopen'd at runtime), and
  freealut 1.1.0 direct-compiled (OpenAL Soft ships no ALUT; llaudio
  uses alutInit/alutExit/alutCreateBufferFromFile(Image)). CMake deps
  use ANDROID_STL=c++_shared to match the viewer link.

Upstream viewer libraries now compiling for arm64-v8a (NDK 28.2,
C++20, -fPIC, LL_SDL_WINDOW=1 for the SDL backend): previous 282 TUs
plus llprimitive 15/15, llphysicsextensionsos 6/6, llplugin 7/7,
llappearance 16/16, llrender 23/23, llaudio 6/6, llwindow 12/12
(desktop mac/win/X11/Mesa backends excluded, SDL backend compiled),
llui 107/107 — 474 upstream translation units across 19 libraries, plus `android/mobile/`. Android-isolated fixes: llpluginsharedmemory
file-backed mmap under ANDROID (bionic has no shm_open/shm_unlink;
segment file under $TMPDIR, same cross-process semantics),
llwindowsdl fontconfig guarded out on Android (fallback-font lookup
returns no match; Android font stack is the eventual source),
llgamecontrol includes lldefs.h for llmin/llmax (normally via
precompiled header; harmless on desktop).

GL/GLES blocker, measured: llrender's direct undefined gl* symbols
number 107, of which only 4 are absent from GLESv3 core:
glDrawBuffer, glGetCompressedTexImage, glGetQueryObjectui64v,
glGetTexImage. But llgl.cpp also loads 668 entry points by name via
SDL_GL_GetProcAddress, 314 of which are not GLES3 core (DSA, compute,
1D textures, named-framebuffer, etc.). Most are loaded-but-uncalled in
the libraries compiled so far; the called-and-missing set in
llrender/llui/llappearance is the 4 above, plus glPolygonMode called
from newview (wireframe). The real GLES work is therefore: null-check
or stub the loaded-but-absent pointers, replace the 4+1 called
functions, and convert 219 desktop GLSL shaders to GLSL ES — the
shader conversion remains the large piece. SDL3 itself references 57
GLES gl* symbols, all satisfied by libGLESv1_CM/libGLESv2/libGLESv3.

**Link:** `libslcore.so` (ELF64 AArch64, 78 MB unstripped) links all
19 viewer libraries + mobile modules (whole-archive) + every dep above.
With `-Wl,--no-undefined` it fails on exactly 4 symbols, all defined in
newview, which is the next stage: `gSavedSettings` (llviewercontrol),
`gAlphaMaskProgram` (llviewershadermgr), and the vtables for
`LLSelectFirstFilteredItem`/`LLOpenFilteredFolders`
(llinventoryfunctions). No other undefined symbols: the 845 undefined
imports are otherwise Android system libraries (libc/libc++_shared/
libm/libdl/liblog/libz/libandroid/libEGL/libGLESv3/libGLESv2/
libGLESv1_CM/libOpenSLES NEEDED set). `SL_NO_UNDEFINED=0` in
link-core-arm64.sh links it for audit purposes.

Next: newview (685 TUs; needs llwebrtc/WebRTC, CEF/Dullahan media
replacement, Havok/KDU proprietary fallbacks), GLES shader conversion,
Android lifecycle/surface + SDL Java shim + APK packaging, mobile
screens. No APK exists; nothing has run on a phone.

## Addendum 2027-01-01 (5): newview + GLES + first APK

Android only — no desktop target was built. James: "Keep building to
you have an APK" and "it's name is second life and it uses second
life icon".

**newview compiles 683/683 TUs for arm64-v8a** (682 upstream:
680 viewer_SOURCE_FILES + llappviewerlinux.cpp + llvoicewebrtc.cpp,
incl. gltf/*.cpp; +1 Android llwebrtc fallback TU). Excluded,
documented in build-viewer-libs-arm64.sh: llappviewermacosx.cpp,
llappviewerwin32.cpp, llwindebug.cpp, llvelopack.cpp (platform),
llenvadapters/llsrv/llwldaycycle + newview's llcallbacklist.cpp
(dead upstream; llcommon's llcallbacklist.cpp is the real one and
now compiles — the earlier global EXCLUDE had wrongly dropped it,
found at link time). viewer_components/login (lllogin.cpp) added
as the `login` library. Total viewer code: 19 libraries (483 TUs
incl. new llgles.cpp) + newview 683 + login 1 + android/mobile.

**Fallbacks for unavailable proprietary/desktop pieces**
(android/fallbacks/FALLBACKS.md): voice/WebRTC unavailable through
the real llwebrtc interface (zero devices, VOICE_STATE_CLOSED,
voice controls disabled via isVoiceWorking()=false; no
RECORD_AUDIO permission); CEF/VLC media absent-plugin path already
in upstream (NoPlugin notification, version report says
Unavailable on Android); Havok→llphysicsextensionsos,
KDU→OpenJPEG, BugSplat/Velopack/Discord/Tracy platform-excluded.
Known gap: generateSerialNumber hashes empty string on Android.

**GLES3** (android/gles/README.md): ES version-string parse fixed
(was 0.0, now 3.0); absent proc-loaded pointers shimmed only when
null (glDrawBuffer→glDrawBuffers, glGetTexImage implemented via
FBO+glReadPixels, glGetQueryObjectui64v widened, glPolygonMode
no-op+log — wireframe renders filled, glClearDepth/glDepthRange
f-variants, etc.); SDL requests ES 3.0 profile on Android and
verifies the granted context; shader translator at llshadermgr
load point emits GLSL ES 3.00 — **214/219 shaders translate
clean**, 5 blocked and already version-gated off at GL 3.0
(geometry stage, samplerCubeArray reflection probes, CAS).
On-device GLSL compile is NOT proven (structural harness only).

**APK**: `secondlife-viewer.apk`, 103,478,450 bytes, sha256
d6581389b51707c60f922f23eca46064190785992901d1adcf680c2bfb1ee5a6.
Package com.james.secondlifeviewer, versionCode 1, versionName
26.5.0-android1, minSdk 26 / targetSdk 34, arm64-v8a only,
label exactly "Second Life", launcher icon from the repo's own
indra/newview/icons/release/secondlife_1024.png (mipmaps
48–192px + adaptive icon). libmain.so 71 MB stripped (129 MB
unstripped kept outside repo) links `--no-undefined`; 886
undefined symbols, all Android system imports; SDL_main/SDL_AppInit
exported. libc++_shared.so packaged beside it. viewer-data.zip
20 MB / 6,377 files (app_settings, skins, character, fonts from
upstream 3p-viewer-fonts archive sha1-verified + Inter variable,
ca-bundle.crt) extracted on first run to app-specific storage;
LLDir_Linux Android branch reads $SL_VIEWER_DATA_DIR/$TMPDIR/$HOME
and ca-bundle from the data dir. Permissions: INTERNET +
ACCESS_NETWORK_STATE only. Signed v2+v3, own RSA4096 keystore
outside the repo (cert SHA-256 d008587d…6092). zipalign -P 16
verified; resources.arsc, native libs and viewer-data.zip Stored.
Build: android/scripts/build-apk-arm64.sh (manual aapt2/javac/d8;
see android/docs/PACKAGING.md for the exact command).

**Not proven — phone verdict required**: install, launch,
SDL_main start, first-run extraction, login, world rendering
(on-device shader compile, texture compression format selection
S3TC vs ETC2/ASTC unaddressed), touch controls in the real UI
(mobile modules compiled in but not yet wired into newview input),
rotation/backgrounding, thermals. curl 7.54.1/OpenSSL 1.1.1w are
EOL upstream pins and must be bumped before any public release
beyond James's own testing.

## Addendum 2027-01-01 (6): android1 black screen -> android2 candidate

Phone verdict on android1 (James, screenshots): installs, launches
to a completely black landscape screen, shows nothing; recents
shows the Second Life icon on a black card. Process alive (surface
present), no visible frame, no reachable log.

Root-cause analysis from code (ranked):
1. **Hidden window + no swap until login (proven mechanism).**
   LLWindowSDL::createContext creates the SDL window with
   SDL_PROP_WINDOW_CREATE_HIDDEN_BOOLEAN=true; the only show() on
   the startup path is in STATE_LOGIN_SHOW (llstartup.cpp), and
   display_startup() early-returns when !getVisible(), so nothing
   draws or swaps during the whole of LLAppViewer::init() — which
   runs entirely inside SDL_AppInit, before the first
   SDL_AppIterate. Any slow/blocked init step (settings, fonts,
   feature table, pipeline/shader init, spellcheck) therefore
   presents as a silent black surface indefinitely. On desktop a
   separate splash screen covers this; Android has none.
2. **No diagnostics reachable.** Viewer log went to app-internal
   storage; a black screen gave James nothing to send back.
3. Possible contributors not provable host-side: GL context
   creation failure (isValid() only checked mWindow, so a
   context-less window would render black forever), shader
   compile stalls on-device, extraction failure leaving
   initConfiguration to LL_ERRS into an SDL message box before
   video init. viewer-data.zip contents were verified correct
   (settings_files.xml, panel_login.xml, fonts, ca-bundle present);
   SDL_main/SDL_App* exports verified in the shipped libmain.so.

android2 changes (Android-only guards; desktop untouched):
- Window created visible on Android; SDL_ShowWindow + dark-blue
  clear + swap immediately after context creation (proves
  presentation), GL vendor/renderer/version + window/pixel size
  logged. isValid() now requires a GL context on Android.
- Download/secondlife.log every session (MediaStore, no storage
  permission; overwritten each launch): Java milestones
  (extraction timing, data-file checks), then native dup2 of the
  log fd onto stdout/stderr capturing all LLError + SDL log
  output, startup milestones (SDL_AppInit, init() result,
  AppIterate, window/GL, first display_startup swap), and a
  signal handler writing crash signal + backtrace addresses.
- Honest status overlay ("Second Life / Starting…/Initializing…/
  Loading…", failure text naming the log) hidden after the first
  startup frame swaps.
- versionCode 2, versionName 26.5.0-android2, same keystore
  (cert d008587d…6092) — installs over android1 keeping data.
  APK 103,490,738 bytes, sha256
  defb1c04d1078f1f876b3ece1cf937276ff82cf1d3411f801777b080aa870a5a.
  Verified: zipalign -P 16, apksigner v2+v3 same cert, aapt2
  badging (label Second Life, icon, code 2), resources.arsc /
  libmain.so / libc++_shared.so / viewer-data.zip Stored,
  892 undefined dynamic symbols all Android system imports.

Candidate only — not claimed fixed. Phone must confirm: status
overlay + blue first frame, login screen appearance, and if still
black, Download/secondlife.log now names the exact stopping point.

## Addendum 2027-01-01 (7): android3 — main-thread registration deadlock

James's android2 Download/secondlife.log (13 lines): extraction fine
(1082 ms, settings/panel_login present), SDL_AppInit entered, then
logcontrol.xml parse error, then final line
`LLVersionInfo::getInstance() dispatching to main thread` — no crash,
no window/GL milestone, init() never reached.

Root cause (code-proven): llthread.cpp identified the viewer main
thread by first caller of on_main_thread(). On Android libmain.so is
loaded on the Java UI thread, whose static initializers can win that
heuristic; the viewer runs on SDL's thread. LLVersionInfo construction
in SDL_AppInit therefore dispatched via LLMainThreadTask/LLEventTimer
to a main loop that had not started (init runs inside SDL_AppInit) and
blocked on the future forever.

android3 changes:
- llthread.h/.cpp: register_main_thread() explicitly claims the role
  (mutex-guarded id; first-caller heuristic kept as desktop fallback).
  SDL_AppInit (Android) registers the SDL thread before any singleton
  construction and logs on_main_thread + LLVersionInfo milestones.
- logcontrol.xml: packaged file is byte-identical to valid upstream
  (2321 bytes, sha256 verified in the APK data zip), so packaging is
  not the cause; Java milestone now logs extracted size and the XML
  parser logs expat error code/line/column/byte on Android to
  distinguish truncated extraction from parser issues next log.
- versionCode 3, 26.5.0-android3, same keystore — installs over
  android2. APK 103,490,738 bytes, sha256
  d6e6627af53360f8c83de4fac34b0baf0b676e53e059120da1ba49893d829404.
  Verified: zipalign -P 16, apksigner v2+v3 cert d008587d…6092,
  aapt2 badging label Second Life/icon/code 3, resources.arsc +
  libmain.so + libc++_shared.so + viewer-data.zip Stored, 893
  undefined dynamic symbols (Android system imports; --no-undefined
  link), llcommon+newview 779/779 TUs compiled arm64.

Candidate only — not claimed fixed. Phone must confirm log passes
LLVersionInfo, reaches init()/window/GL milestones and login screen;
if it stops later, Download/secondlife.log names the phase.

## Addendum 2027-01-01 (8): android4 MakeCurrent crash -> android5; ANGLE/Vulkan evaluation

James's android4 log: single Download/secondlife.log worked; init
reached createContext, SDL_CreateWindowWithProperties OK (1024x738,
OPENGL property set), SDL_GL_CreateContext OK (ES 3.0 profile,
depth24/stencil8, no MSAA requested), then SIGSEGV fault_addr=0 in
the redundant SDL_GL_MakeCurrent, backtrace absolute pcs only.

Diagnosis: SDL's EGL CreateContext already makes the context current
internally (SDL_EGL_CreateContext calls SDL_EGL_MakeCurrent and fails
creation if that fails) and SDL_GL_CreateContext records the pair as
current, so the viewer's second MakeCurrent should early-return in
SDL_GL_MakeCurrent. On device it evidently did not (TLS
current-tracking mismatch and/or device EGL driver crash on the
repeated eglMakeCurrent). android5: skip the redundant call when SDL
reports this window/context current (logging current window/context,
EGL display/context/surface, egl_error, window flags, and the exact
GL attributes requested); otherwise retry MakeCurrent with event
pumping (surface readiness) up to 50x100ms. SDL_PumpEvents before
window creation. Crash handler now prints module + relative offset
(dladdr) so frames symbolicate against unstripped libmain.so.

ANGLE (GLES-over-Vulkan), James asked to pursue it: evaluated, NOT
bundled in android5 — no clean source exists this pass. Evidence:
google/angle and PojavLauncherTeam/angle both have zero GitHub
releases (no pinned prebuilt arm64 libEGL/libGLESv2 to bundle);
upstream ANGLE DevSetup states building ANGLE for Android is heavily
dependent on the Chromium toolchain (depot_tools/gclient/GN/ninja,
Chromium checkout for Android), a multi-GB sync+build, not a pinned
tarball like every other dep here. Wiring is ready drop-in:
ViewerActivity detects libEGL_angle.so/libGLESv2_angle.so in the
native lib dir and publishes $SL_ANGLE_EGL/$SL_ANGLE_GLES; init_sdl
sets SDL_HINT_EGL_LIBRARY/SDL_HINT_OPENGL_LIBRARY from them (SDL
3.2.24 supports both) and logs ANGLE vs native EGL; GL vendor/
renderer strings already logged after context creation will prove
which implementation loaded. Remaining work to actually ship ANGLE:
(1) build ANGLE arm64 Vulkan backend from a pinned commit via
Chromium toolchain (or find a legitimate pinned prebuilt + license),
(2) rename/soname-patch libs to *_angle, (3) relink libmain.so
without DT_NEEDED system libEGL/libGLESv3 and route direct gl*/egl*
calls through ANGLE proc addresses, otherwise viewer GL calls bypass
ANGLE even if SDL uses it, (4) verify renderer string shows
ANGLE/Vulkan on device. Native Vulkan renderer rewrite: out of scope.

android5: code 5, 26.5.0-android5, same keystore, installs over
android4 (rollback kept). APK 103,490,738 bytes, sha256
d38ce61735bab9db18bdb8360f94248755c4db81db24d4511319fbec87f6c585.
Verified: zipalign -P 16, apksigner v2+v3 cert d008587d...6092,
aapt2 label Second Life/icon/code 5/arm64-v8a, resources.arsc +
libmain.so + libc++_shared.so + viewer-data.zip Stored, 892
undefined dynamic symbols (Android system imports; --no-undefined
link), llwindow+newview 696/696 TUs. Candidate only — phone must
confirm createContext passes to window/GL + login screen; if it
crashes, the log now has relative offsets + EGL state.

## Addendum 2027-01-01 (9): android6 — null GL function pointers

James's android5 log: MakeCurrent skip worked, then SIGSEGV
fault_addr=0, only frame libmain.so+0x3b19554. Symbolicating that
offset against the exact android5 unstripped libmain.so gives
crash_handler itself — _Unwind_Backtrace from the signal handler
never crossed the signal frame, so the faulting frame was lost.

Root cause, from code: in this codebase gl* names are function
POINTERS (llglheaders.h: extern PFNGLGETSTRINGPROC glGetString;
llgl.cpp defines them nullptr, loaded by LLGLManager::initGL after
createContext returns). The Android block added in android2 called
glGetString/glViewport/glClearColor/glClear directly inside
createContext — a call through a null pointer. That was the
android3/4/5 segfault all along, not SDL_GL_MakeCurrent (android4's
log simply had no milestone between MakeCurrent and the crash).

Fix: load local copies via SDL_GL_GetProcAddress, null-check each,
milestone every step after MakeCurrent through first swap and
createContext return; crash handler now prints ucontext fault PC/LR
module-relative. Pre-creation depth/stencil=0 in the android5 log
was SDL's not-yet-created GetAttribute answer; actual post-creation
values now logged (request remains 24/8).

android6: code 6, 26.5.0-android6, same keystore, installs over
android5 (rollback kept). APK 103,494,834 bytes, sha256
4d015cbcae383c2a8a15af78e74ff94141545e77d9f631d001f6ae9523ebc9c6.
Verified: zipalign -P 16, apksigner v2+v3 cert d008587d...6092,
aapt2 label Second Life/icon/code 6, resources.arsc + libmain.so +
libc++_shared.so + viewer-data.zip Stored, llwindow+newview
696/696 TUs, --no-undefined link. Candidate only — phone must
confirm window/GL milestones, first frame, login screen.

## Addendum 2027-01-01 (9): android7 basic-shader GLES fix

James's android6 screenshot/log: UI renders (status overlay, Fatal
Error dialog), GL up on Qualcomm Adreno 750, OpenGL ES 3.2, then
basic shader windlight/atmosphericsVarsV.glsl fails compile:
"INTERNAL ERROR: no main() function!" setShaders fatal +
intentional crash in LLViewerShaderMgr::setShaders <-
LLPipeline::init <- initWindow.

Root cause: basic/include shaders (34 files: atmospherics, lighting,
deferred utils, skinning, texture utils...) have no main(); desktop
GL compiles them as standalone objects and glAttachShader-links them
with the program's main shader. The Adreno GLES compiler rejects
no-main shader objects at compile time. All 34 audited: none has
main(); only lighting/light*F declare a fragment output
(frag_color), the rest declare varyings/uniforms/functions.

Fix (Android-isolated, desktop path unchanged): loadShaderFile on
Android translates and caches no-main files (sentinel handle 1,
never attached); LLGLSLShader::createShader records the program's
basic includes first (attach*Object only records names, in attach
order, and settles indexed-texture channels), then each stage's
main shader is assembled as ONE GLSL ES translation unit:
#version 300 es + extra_code (precision, stage/GBUFFER defines,
program defines, indexed diffuseLookup, GBufferInfo) + basic bodies
under the defines they were loaded with (global attribs; program
defines restored afterwards) + main body. Duplicate top-level
declarations/prototypes and duplicate struct definitions (e.g.
TerrainMix/PBRMix in pbrterrainUtilF + pbrterrainF) that desktop
linking merges across objects are de-duplicated, first wins. A
no-main file inside mShaderFiles (deferred/SMAA.glsl) is detected
and folded into its stage on a second pass. Cache/per-program lists
live in static storage so LLShaderMgr/LLGLSLShader class layouts
are unchanged. Host checks: translator harness 219 shaders, 214
clean / 5 blocked (all version-gated off); assembly simulation over
representative deferred/water/avatar/terrain programs: exactly one
main, no duplicate function definitions (one overload pair), structs
de-duplicated. On-device Adreno compile remains ground truth.

Orientation/keyboard (android6 screenshot was portrait with keyboard
up despite sensorLandscape manifest): SDL's Android backend was
overriding orientation from its default hint, and createContext
called SDL_StartTextInput unconditionally, raising the soft
keyboard at startup. android7 sets SDL_HINT_ORIENTATIONS=
"LandscapeLeft LandscapeRight" in init_sdl, ViewerActivity requests
sensorLandscape explicitly, and text input starts only from
setLanguageTextInput() (called while a text field is focused/drawn),
so the keyboard appears for login/text entry, not at startup.

android7: code 7, 26.5.0-android7, same keystore, installs over
android6 (rollback kept). APK 103,503,026 bytes, sha256
f4cd3a6b89569073f707c058282872ec26d6f40fb93e1335d0685edb4cdbbb80.
Verified: zipalign -P 16, apksigner v2+v3 cert d008587d...6092,
aapt2 label Second Life/icon/code 7/arm64-v8a, resources.arsc +
libmain.so + libc++_shared.so + viewer-data.zip Stored,
--no-undefined link, 0 undefined symbols beyond Android system
imports. Candidate only — phone must confirm landscape, no keyboard
at startup, basic shaders load, login screen.

## Update 2027-01-01 (10): android8 — implicit conversions + render targets

android7 phone verdict: landscape + no startup keyboard fixed, basic
shaders passed ("Loaded basic shaders"), then water shaders failed
Adreno compile: implicit int->float conversions rejected in GLSL ES
(environment/waterV.glsl clamp/calcAtmosphericVars; waterF.glsl
`uniform float > const int`, clamp/min/sqrt overloads, int assigned
to float), link failed, later bind() ASSERT (mProgramObject != 0)
fatal. The log's extension list includes
GL_EXT_shader_implicit_conversions.

Fix: runtime-gated header. LLShaderMgr checks
gGLManager.mGLExtensions once (logged); when present, shaders get
"#version 310 es" + "#extension GL_EXT_shader_implicit_conversions
: enable" as the first lines (extension is written against GLSL ES
3.10 per Khronos spec; glslang only honors it at 310, verified).
Extension table covers int/uint/ivec/uvec -> float/vec, binary
operators and function overloading -- exactly the water errors.
When absent, plain "#version 300 es" (unsupported :enable would
itself error) and failed programs degrade in bind() (below).
Also fixed: translator fragment-output pinning hit multiline
function prototypes ("out vec3 specular);" got layout(location));
paren-depth tracking added.

bind() degradation (Android only): mProgramObject == 0 logs once
per program, unbinds current program, returns -- no fatal assert;
that feature renders nothing, startup continues.

Render targets (same log: every addColorAttachment failed, "Unable
to allocate screen buffer at any resolution"): GLES requires
format/type matching the sized internal format; desktop passes
GL_RGBA/GL_UNSIGNED_BYTE for GL_RGBA16F/GL_RGB10_A2/GL_RGB.
android_es_texture_params maps to ES-valid pairs (RGBA16F->HALF_FLOAT,
RGB10_A2->UNSIGNED_INT_2_10_10_10_REV, RGB->RGB8/RGB, RGBA->RGBA8,
RGBA16->RGBA16F, R11F_G11F_B10F, R/RG variants), used in
addColorAttachment + resize, with fmt/res/gl_error logged on failure.

Harness: translator 219 shaders 214 clean / 5 known-blocked, both
header modes. glslangValidator 16.7.0 standalone validation
(android/gles/tests/validate_glslang.py, common defines + dummy
main for includes): 165/219 clean without extension (32 files with
implicit-conversion-class errors) -> 192/219 with 310+extension
(7 files, mostly missing-include/define artifacts: diffuseLookup,
HAS_NOISE, SMAA gating, samplerCubeArray known-blocked). Water
class1 V/F glslang-clean with extension. Assembled-program and
Adreno compile remain ground truth.

android8: code 8, 26.5.0-android8, same key, installs over
android7 (rollback kept). APK 103,507,122 bytes, sha256
044b5f9e6380cdf4df5b72bc039f114fdfa556382c82302f11b4f3394f134acd.
Verified: zipalign -P 16, apksigner v2+v3 cert d008587d...6092,
aapt2 label Second Life/code 8/arm64-v8a, resources.arsc +
libmain.so + libc++_shared.so + viewer-data.zip Stored,
--no-undefined link. Candidate only -- phone must confirm log
"GL_EXT_shader_implicit_conversions present", water shaders load,
screen buffer allocates, login screen.

## Addendum 2027-01-02 (9): android9 display audit

James: "Audit everything, let's clear all bugs preventing it from
displaying. Locked to landscape mode as well." android8 log/screenshot
evidence: landscape 3120x1440, no keyboard at startup, extension
enabled, basic shaders loaded, waterF fixed, waterV 1 error
(clamp line 392), water link failed, LUT program failed, pipeline
init completed, init() returned 1, SDL_AppIterate #2 bind() on
failed program '' skipped, then LLRender::flush ASSERT
sCurBoundShaderPtr != nullptr fatal.

Root chain: clamp(pow(haze_glow, glow.z), -100000, 100000) in
windlight/atmosphericsFuncs.glsl (folded into waterV) is rejected
by Adreno even with GL_EXT_shader_implicit_conversions. GLSL ES
forbids redeclaring built-ins (glslang verified), so the translator
now rewrites integer-literal clamp bounds to float literals
(min/max only with a float-literal first arg; int cases like
min(i,14) and clamp(int(...),0,255) preserved). Water failure then
cascaded in setShaders: `loaded=false` gated effects/interface/
object/deferred, so gUIProgram never loaded (empty name in bind
log) and first UI flush had no bound program. Android now loads
each shader group independently (water/effects/interface failures
reset loaded; object/deferred failures degrade with a warning
instead of LL_ERRS), and LLRender::flush drops queued geometry
with a once-only log when no shader is bound instead of the fatal
assert. LUT failure was a cascade consequence (deferred program
never loaded), addressed by the same decoupling.

Audit table (display path):
- SDL_AppInit/initWindow/window/GL: OK on device (3120x1440
  landscape, ES 3.2 Adreno 750, first clear swapped).
- Orientation: locked landscape in manifest (sensorLandscape),
  SDL_HINT_ORIENTATIONS="LandscapeLeft LandscapeRight", and
  ViewerActivity request; screenshot landscape, no portrait path.
- Keyboard: only on text-field focus (android7); none in shot.
- Basic shaders: loaded. Water: clamp fixed above. Interface/UI
  (uiV/uiF): glslang-clean standalone; now actually reached via
  cascade decoupling. Effects/object/deferred: same.
- Render targets: ES format pairs (android8); no screen-buffer
  failure in android8 log.
- Fonts/login assets: dialog text renders; panel_login.xml and
  settings present in extracted data; system-font-path warnings
  are noise (bundled fonts used).
- Noise/deferred, not display blockers: GL ERROR 1281 entering
  first loadShaderFile (leftover, cleared by the check itself),
  logcontrol.xml expat EOF abort (packaged file valid upstream),
  colors.xml/settings_install.xml missing (optional user files),
  feature-list warnings (Class0/Low masks), emoji file, proxy
  config, voice unavailable fallback.
- Harness: translator 219 shaders 214 clean / 5 known-blocked;
  glslang standalone with extension 192/219 clean (remaining
  mostly missing-include/define/indexed artifacts + known
  blocked); clamp rewrite verified in emitted atmosphericsFuncs
  (-100000.0/100000.0) with int cases preserved.

android9: code 9, 26.5.0-android9, same key, installs over
android8 (rollback kept). APK 103,515,314 bytes, sha256
eed44652503d7051961852a4b7781566c56fdb3cd34b4495f1ba5a413b346198.
Verified: zipalign -P 16, apksigner v2+v3 cert d008587d...6092,
aapt2 label Second Life + icon/code 9/arm64-v8a, resources.arsc +
libmain.so + libc++_shared.so + viewer-data.zip Stored,
--no-undefined link, llrender+newview 708/708 TUs. Candidate --
phone must confirm water/interface/object/deferred shader groups
load (or degrade named), first display_startup frame, login screen.
