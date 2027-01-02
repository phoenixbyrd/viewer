# Second Life Viewer — Android port (`android/mobile-port`)

A genuine mobile adaptation of the C++ viewer, built in stages. Read
[`../ANDROID_PORT_AUDIT.md`](../ANDROID_PORT_AUDIT.md) first: it documents
why there is no viewer APK yet (zero Android support upstream, ~40
desktop-only third-party libraries, desktop OpenGL/GLSL, CEF media,
proprietary Havok/KDU) and the ranked roadmap.

## What exists on this branch today

- `ANDROID_PORT_AUDIT.md` — full source audit with evidence and roadmap.
- `android/mobile/` — portable C++17 mobile modules with host unit tests:
  - `llmobilelayout.*` — centralized responsive layout manager (dp
    geometry, insets/cutout/keyboard, bottom-bar vs rail navigation,
    bottom-sheet vs side-panel, joystick/action-cluster placement).
  - `llmobiletouch.*` — multitouch controller: analog virtual joystick
    (fixed/floating, dead zone, run band), camera drag, pinch zoom,
    tap/long-press, contextual action buttons, strict pointer ownership.
  - `llmobilegraphics.*` — Battery Saver/Low/Balanced/High/Ultra presets
    mapped to real viewer settings.
  - `tests/test_mobile.cpp` — 68 checks: layout at phone/foldable/tablet
    sizes in both orientations, keyboard inset, gesture ownership,
    pinch-no-tap, cancel-stops-movement, simultaneous
    joystick+camera+button.
- `android/docs/MOBILE_UI_DESIGN.md` — how every mobile control maps onto
  existing viewer APIs (`LLAgent`, `LLAgentCamera`, `LLViewerJoystick`,
  picking, inventory/chat/people systems).
- `android/ci/android.yml` — GitHub Actions workflow for the Android
  modules (host tests + arm64-v8a cross-compile). It lives here rather
  than `.github/workflows/` because the fork owner's token lacks the
  `workflow` scope; move it to `.github/workflows/android.yml` with a
  workflow-scoped token to activate it. It deliberately does **not**
  claim to build the viewer or produce an APK.

## Verified so far (host + cross-compile, not on a phone)

```sh
# Host tests
g++ -std=c++17 -Wall -Wextra -O2 -o /tmp/test_mobile \
  android/mobile/tests/test_mobile.cpp android/mobile/llmobilelayout.cpp \
  android/mobile/llmobiletouch.cpp android/mobile/llmobilegraphics.cpp
/tmp/test_mobile        # 68 checks, 0 failures

# arm64-v8a cross-compile of the mobile modules (NDK 28.2)
$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin/clang++ \
  --target=aarch64-linux-android26 -std=c++17 -fPIC -shared \
  -o libllmobile.so android/mobile/llmobile*.cpp
# -> ELF64 AArch64 shared library
```

These modules are new code written for the port. **No upstream viewer
code has been compiled for Android yet**, and no APK exists. The next
roadmap steps (cross-compiling the third-party dependency set, SDL3-
Android window backend, GLES/GLSL-ES shader path) are in the audit.

## Rules for this branch

- Desktop builds stay untouched; Android changes are additive and
  isolated under `android/` or behind `ANDROID` CMake conditions.
- No placeholder controls, no shell/launcher APK pretending to be the
  viewer, no feature claimed working without a test or a device check.
- No secrets, keystores, passwords, or APKs are committed.

## Update 2027-01-01: upstream libraries compiling for arm64

Android only — no desktop target is built. With NDK 28.2
(`aarch64-linux-android26`), actual upstream code now compiles:
llmath 31/31, llcommon 95/96 (Tracy-only `llprofiler.cpp` excluded as
upstream does with `USE_TRACY=OFF`), llxml 4/4, plus `android/mobile/`.
Scripts: `android/scripts/build-deps-arm64.sh` (pinned deps) and
`android/scripts/build-viewer-libs-arm64.sh`. Two Android-isolated
bionic fixes in llcommon (pthread_cancel, glibc version). Not yet
linkable: needs `-fPIC` rebuild (script updated) and compiled Boost
libraries for arm64. No APK; nothing has run on a phone. Details in
the audit addendum.

## Update 2027-01-01 (2): libslcore.so links

Compiled Boost (14 libraries incl. Context/Fiber with arm64 AAPCS ELF
assembly), meshoptimizer, libpng, libjpeg-turbo and OpenJPEG now build
for arm64-v8a from `android/scripts/build-deps-arm64.sh`. Upstream
llmath/llcommon/llxml/llfilesystem/llmeshoptimizer/llimage/
llimagej2coj (149 TUs) + `android/mobile/` link with
`android/scripts/link-core-arm64.sh` into `libslcore.so` (ELF64
AArch64, 12 MB, `--no-undefined`; only Android system imports remain).
Next: curl/OpenSSL for llmessage. No APK; nothing has run on a phone.
Details in the audit addendum.

## Update 2027-01-01 (3): llmessage + llcorehttp link

OpenSSL 1.1.1w, nghttp2 1.64.0, curl 7.54.1 (HTTP/2 enabled),
websocketpp 0.8.2 (with our Boost 1.90 Asio compatibility rewrite in
the deps script) and compiled Boost.JSON now build for arm64-v8a.
Upstream llmessage 73/73, llcorehttp 24/24, llinventory 17/17 and
llcharacter 19/19 compile — 282 upstream TUs across 11 libraries —
and `libslcore.so` (ELF64 AArch64, 23 MB) links `--no-undefined`
with only Android system imports unresolved. curl/OpenSSL match
upstream's EOL pins for now and must be bumped before any public
APK. Next: llprimitive. No APK; nothing has run on a phone. Details
in the audit addendum (3).

## Update 2027-01-01 (4): llprimitive + next libraries/deps

SDL3 3.2.24, FreeType 2.13.3, libogg/libvorbis, OpenAL Soft 1.24.2
(OpenSL backend) + freealut, libxml2, minizip-ng, colladadom 1.4,
hunspell, glext/vhacd/tinygltf/nanosvg headers and compiled
Boost.Regex now build for arm64-v8a from
`android/scripts/build-deps-arm64.sh`. Upstream llprimitive 15/15,
llphysicsextensionsos 6/6, llplugin 7/7, llappearance 16/16,
llrender 23/23, llaudio 6/6, llwindow 12/12 (SDL backend), llui
107/107 compile — 474 upstream TUs across 19 libraries.
`libslcore.so` (ELF64 AArch64, 78 MB) links everything; with
`--no-undefined` exactly 4 symbols remain, all defined in newview
(gSavedSettings, gAlphaMaskProgram, two llui functor vtables).
Measured GLES gap: llrender direct gl* undefined 107, only 4 absent
from GLESv3; llgl.cpp loads 668 entry points by name, 314 not GLES3
core, most loaded-but-uncalled; 219 desktop shaders still need GLSL
ES conversion. Next: newview, shader conversion, lifecycle/APK.
No APK; nothing has run on a phone. Details in audit addendum (4).

## Update 2027-01-01 (5): first APK — "Second Life"

newview 683/683 + login compile for arm64-v8a; GLES3 shims +
GLSL ES shader translator (214/219 clean); voice/media/physics
fallbacks behind real interfaces (android/fallbacks/FALLBACKS.md).
`libmain.so` (71 MB stripped) links `--no-undefined`, SDL_main
exported. APK `secondlife-viewer.apk` (103,478,450 bytes, sha256
d6581389…ee5a6): com.james.secondlifeviewer, 26.5.0-android1
(code 1), minSdk 26/target 34, arm64-v8a, label "Second Life",
icon from indra/newview/icons/release/secondlife_1024.png,
viewer-data.zip (6,377 files) extracted on first run, signed
v2+v3 with a keystore outside the repo. Nothing has run on a
phone yet — install/launch/login/render/touch are the phone
verdict. Details in audit addendum (5) and
android/docs/PACKAGING.md.

## Update 2027-01-01 (6): android2 — black-screen candidate

android1 launched to a silent black screen on James's phone
(hidden SDL window, no swap until STATE_LOGIN_SHOW, no reachable
log). android2 (code 2, installs over android1): visible window
with an immediate clear+swap, status overlay, and
Download/secondlife.log capturing Java milestones + all viewer/SDL
log output + crash backtraces. Candidate — phone verdict pending;
if still black, the log names where startup stopped. Details in
audit addendum (6).

## Update 2027-01-01 (7): android3 — main-thread deadlock candidate

android2's log ended at `LLVersionInfo::getInstance() dispatching to
main thread`: the Java UI thread had won llthread.cpp's first-caller
main-thread heuristic at library load, so singleton construction on
the SDL thread dispatched to a main loop that had not started.
android3 registers the SDL thread as viewer main thread in
SDL_AppInit before any singleton, logs the milestones, and adds
logcontrol.xml size/expat-error diagnostics. Code 3, installs over
android2. Candidate — phone verdict pending. Details in audit
addendum (7).

## Update 2027-01-01 (8): android4 — createContext segfault candidate

android3's log: main-thread fix worked, init() ran through settings,
grid, HTTP, UI, cache, then SIGSEGV in LLWindowSDL::createContext
after SDL's pixel-format log, before the window/GL milestone, with no
backtrace (viewer signal handler had replaced diag's). android4:
diag crash handler reinstalled at createContext entry, milestone per
SDL call, SDL_GL_SHARE_WITH_CURRENT_CONTEXT only when a context is
current, null-safe GL string logging (bionic %s NULL). Single log
file: exactly Download/secondlife.log, reused/truncated each launch,
all secondlife* duplicates deleted (James). Also: user-settings
absolute-path doubling fixed, texture.entries parent recreated,
UniqueID from hashed ANDROID_ID. Code 4, installs over android3.
Candidate — phone verdict pending.

## Update 2027-01-01 (9): android5 — MakeCurrent crash candidate; ANGLE evaluated

android4 crashed instantly: SIGSEGV in the redundant
SDL_GL_MakeCurrent after successful SDL_GL_CreateContext (which
already makes the context current internally in SDL). android5
skips that call when SDL reports the pair current, logs GL attrs +
EGL state, pumps events for surface readiness, retries otherwise,
and crash backtraces now carry module+relative offsets. ANGLE
(GLES-over-Vulkan) pursued per James: no pinned prebuilt exists
(google/angle + Pojav fork: zero releases; Android build needs the
Chromium toolchain), so not bundled/faked — drop-in wiring is in
(Java detection + SDL EGL/OpenGL library hints + logging), plan and
evidence in audit addendum (8). Code 5, installs over android4.
Candidate — phone verdict pending.

## Update 2027-01-01 (10): android8 candidate

Water-shader implicit int->float failures fixed via runtime-gated
GL_EXT_shader_implicit_conversions ("#version 310 es" + extension
enable when advertised, logged once; plain 300 es otherwise).
Failed programs degrade in bind() instead of fatal assert.
Render-target attachments use ES-valid format/type pairs
(RGBA16F/RGB10_A2/RGB etc.). Translator harness 214/219 clean both
modes; glslang standalone 165 -> 192 clean with extension.
Code 8 / 26.5.0-android8, installs over android7. Candidate --
phone verdict pending (water load, screen buffer, login).

## Update 2027-01-02 (11): android9 display audit

Water clamp(float,int,int) rejected by Adreno despite implicit-
conversions extension: translator rewrites integer-literal clamp
bounds to float literals (int cases preserved; built-in
redeclaration is illegal in ES). setShaders cascade decoupled on
Android so one failed group no longer blocks interface/UI/object/
deferred loading; LLRender::flush drops geometry with a once-only
log when no shader is bound instead of fatal assert. Landscape
locked (manifest sensorLandscape + SDL hint + activity; 3120x1440
on device). Code 9 / 26.5.0-android9, installs over android8.
Candidate -- phone verdict pending (shader groups, login screen).

## Update 2027-01-02 (12): android10 mobile login + login crash fix

Login screen displays and login succeeds on device (android9).
android10: centered 800x300 two-column mobile login card
(android/login/panel_login.xml overlaid at packaging; extraction
stamp includes versionCode so upgrades re-extract), large touch
targets, Log in fully visible, keyboard-resize shift in
LLPanelLogin::reshape. Login crash fixed: geometry normal-debug
shader failure cascaded through loadShadersInterface so
gCopyProgram never loaded; bind() degraded to no program and
LLVertexBuffer::setBuffer/setupVertexBuffer dereferenced the null
bound shader (fault 0x38). Normal-debug skipped on Android;
setBuffer/setupVertexBuffer/drawElements guard null bound shader.
Also: first-run start-bitmap absence is not a load failure;
camera preset copy creates destination dirs. Code 10 /
26.5.0-android10, installs over android9. Candidate -- phone
verdict pending (login layout, keyboard, world after login).
