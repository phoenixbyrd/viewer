# Android APK packaging — Second Life Viewer port

Manual pipeline (no Gradle): **aapt2 + javac + d8 + zip + zipalign +
apksigner**, driven by `android/scripts/build-apk-arm64.sh`.
arm64-v8a only; there is no desktop, 32-bit, or x86 build.

## Layout

```
android/app/
  AndroidManifest.xml
  java/org/libsdl/app/*.java        SDL3 Java shim (see provenance)
  java/com/james/secondlifeviewer/
    ViewerActivity.java             SDLActivity subclass (launcher)
    AssetExtractor.java             first-run runtime-data extraction
  res/values/{strings,styles}.xml
  res/mipmap-*/ic_launcher.png      placeholder icons (see below)
  native/sl_android_entry.cpp       native entry hook (see below)
android/scripts/build-apk-arm64.sh
```

## SDL3 Java shim provenance

`android/app/java/org/libsdl/app/` is copied **verbatim** (license
headers intact) from the pinned SDL3 3.2.24 source tree used for the
native build: `deps/SDL3-3.2.24/android-project/app/src/main/java/org/libsdl/app/`
(11 files, 5,591 lines: SDL, SDLActivity, SDLSurface, SDLAudioManager,
SDLControllerManager, SDLInputConnection, SDLDummyEdit, HIDDevice,
HIDDeviceManager, HIDDeviceUSB, HIDDeviceBLESteamController).
SDL is zlib-licensed (`deps/SDL3-3.2.24/LICENSE.txt`). Do not edit
these files locally; re-copy on SDL version bumps so the Java/native
version check in `SDLActivity.onCreate` (3.2.24) keeps matching.

The launcher icons in `res/mipmap-*/` are likewise the SDL template
icons, as placeholders until the viewer gets its own Android icon.

### Which native libraries SDLActivity loads

Upstream `SDLActivity.getLibraries()` returns `{"SDL3", "main"}` and
`getMainSharedObject()` runs `SDL_main` from the **last** library.
In this port SDL3 is linked **statically** into the viewer library
(the deps build produces `libSDL3.a`; `link-core-arm64.sh` links it
into `libslcore.so`), so there is no `libSDL3.so` to load and the
upstream default would fail. `ViewerActivity.getLibraries()` therefore
builds the list from what is actually packaged, in dependency order,
always ending with `main`:

- `SDL3` — only if `libSDL3.so` is in the APK / nativeLibraryDir
- `slcore` — only if `libslcore.so` is packaged separately
- `main` — always; `libmain.so` must export `SDL_main`

So both final-link shapes work with no Java change: a single
`libmain.so` (viewer + newview + static SDL3), or
`libslcore.so` + `libmain.so`, or shared SDL3. The packaging script
accepts a directory of `lib*.so` (`SL_NATIVE_DIR`) and/or a single
`.so` packaged as `libmain.so` (`SL_NATIVE_SO`), verifies every
library is an arm64 ELF, and refuses to package without `libmain.so`.

## Manifest decisions

- Package `com.james.secondlifeviewer` (the `com.james.*` convention),
  `versionCode 1`, `versionName 26.5.0-android1` (viewer 26.5.0 per
  `indra/newview/VIEWER_VERSION.txt`).
- `minSdk 26` (matches the `aarch64-linux-android26` native target),
  `targetSdk 34`.
- `sensorLandscape`, immersive (hidden system bars, re-hidden on focus
  regain, in `ViewerActivity`), `configChanges` covering
  orientation/screenSize/keyboard/locale/etc. so rotation and the soft
  keyboard never recreate the activity under SDL.
- `extractNativeLibs=false`: native libs are **Stored** and
  page-aligned (`zipalign -P 16`) in the APK and mapped in place — no
  second copy of a ~80 MB library on disk. Safe with SDL: 3.2.24's
  `nativeRunMain` falls back to `dlopen()` by bare library name, which
  resolves through the library `System.loadLibrary()` already loaded.
  `resources.arsc` is likewise Stored (`aapt2 link -0 arsc`).
- Permissions, minimum only:
  - `INTERNET` — grid login, asset/texture fetch, HTTP caps, media.
  - `ACCESS_NETWORK_STATE` — connectivity awareness / fail fast.
  - **No `RECORD_AUDIO`** yet: voice is not wired into the Android
    build. When it lands, add `RECORD_AUDIO` (+ `MODIFY_AUDIO_SETTINGS`
    if the audio path needs it) and request it at runtime
    (`SDLActivity.requestPermission` exists for this).
  - No storage permission: everything lives in app-specific internal
    storage. No location/camera/contacts/VIBRATE.
- `allowBackup=false` (settings/cache are large and may hold session
  data), `usesCleartextTraffic=false`, GLES 3.0 required
  (`glEsVersion 0x00030000`, the native lib links GLESv3).

## Runtime data: inventory

What the viewer needs at runtime, from `indra/newview/ViewerInstall.cmake`
(the Linux install layout) and `LLDir::getExpandedFilename`
(`indra/llfilesystem/lldir.cpp`), measured in this repo 2027-01-01:

| Path in data tree | Source | Size | Files |
|---|---|---:|---:|
| `app_settings/` (incl. `shaders/` 1.4 MB/219, `windlight/` 480 KB/52, `settings*.xml`, `lindenlab.pem`) | `indra/newview/app_settings` | 3.4 MB | 310 |
| `app_settings/message_template.msg` | `scripts/messages/message_template.msg` | 248 KB | 1 |
| `skins/` (only `default`: `xui/` 28 MB/4,943, `textures/` 5.3 MB/781, `html/`) | `indra/newview/skins` | 33 MB | 5,756 |
| `character/` | `indra/newview/character` | 7.9 MB | 96 |
| `res/` (cursors/artwork bundle) | `indra/newview/res` | 1.2 MB | 48 |
| `res-sdl/` | `indra/newview/res-sdl` | 192 KB | 48 |
| `featuretable_linux.txt` | `indra/newview/featuretable_linux.txt` | 16 KB | 1 |
| `fonts/` | **not in repo** — autobuild package upstream | — | — |
| `ca-bundle.crt` | **not in repo** | — | — |

Total packaged today: ~46 MB raw, **11 MB** as `viewer-data.zip`
(6,367 entries; the skin XUI XML compresses well). Not packaged:
`linux_tools/` (desktop scripts), `icons/` (3.1 MB installer icons),
`*.lproj` (macOS). `local_assets/` and `help/` are created empty at
extraction (LLDir paths exist for them; the repo ships no content).

**Gaps the coordinator must close:**
- `fonts/`: LLDir `LL_PATH_FONTS` = `<data>/fonts`; the repo has no
  `.ttf` at all (upstream gets fonts from an autobuild package).
  Supply a fonts directory via `SL_FONTS_DIR` (script copies it in as
  `fonts/` and warns loudly when absent). Without it the viewer has
  no UI font.
- `ca-bundle.crt`: supply via `SL_CA_BUNDLE`; copied to the data-tree
  root. Note `LLDir_Linux::initAppDirs` sets
  `mCAFile = <executable dir>/ca-bundle.crt`, and on Android the
  executable dir is derived from `/proc/self/exe` (the app_process
  binary) — that path will not exist. Needs an `ANDROID` branch in
  `lldir_linux.cpp` pointing `mCAFile` at the data dir (or wherever
  the TLS stack actually reads it). Same file hardcodes
  `mTempDir = "/tmp"`, which does not exist on Android; point it at
  `$TMPDIR` (ViewerActivity sets it to `<cacheDir>/tmp`).
  `mLLPluginDir`/SLPlugin likewise assume a sibling executable;
  media plugins are out of scope for android1 but will hit this.

## How native code finds the data

`LLDir_Linux` (read-only inspection, `indra/llfilesystem/lldir_linux.cpp`):

- `mAppRODataDir` = `APP_RO_DATA_DIR` if compiled in, else the
  **current working directory** at construction. `initAppDirs("SecondLife")`
  is called with no RO-dir argument (`llappviewer.cpp`), so cwd wins.
  `app_settings/`, `character/`, `fonts/`, `local_assets/` hang off
  `mAppRODataDir`; `mSkinBaseDir = mAppRODataDir/skins`.
- Per-user dir: `$SECONDLIFE_USER_DIR` if set, else
  `$HOME/.secondlife` (via getpwuid, then `$HOME`) — neither exists
  by default on Android. Settings/logs/cache live under it.

So the contract is:

1. APK carries `assets/viewer-data.zip` (**Stored** in the APK; the
   zip itself is deflated). `AssetExtractor` unzips it on first run
   (and whenever versionCode/zip-length stamp changes) to
   `<filesDir>/viewer-data`, via a temp dir + rename so an
   interrupted extraction is never trusted. Extraction is blocking
   in `ViewerActivity.onCreate` before `super.onCreate()` — a few
   seconds on first launch, dark window background showing; later
   launches are a stamp check.
2. `ViewerActivity` sets `HOME=<filesDir>`,
   `SECONDLIFE_USER_DIR=<filesDir>/userdata`,
   `TMPDIR=<cacheDir>/tmp`, `SL_VIEWER_DATA_DIR=<filesDir>/viewer-data`,
   and attempts a reflective `Os.chdir` (no public API) into the
   data dir — all before `super.onCreate()` loads native code.
3. **Required native hook** (one of): link
   `android/app/native/sl_android_entry.cpp` with
   `SL_ANDROID_USE_WRAPPER_ENTRY` and expose the viewer entry as
   `viewer_main()`; **or** call `sl_android_prepare_environment()`
   first thing in the existing `SDL_main`; **or** patch
   `lldir_linux.cpp` under `ANDROID` to take `mAppRODataDir` from
   `$SL_VIEWER_DATA_DIR`. The hook chdirs into the data dir (and
   re-asserts HOME/SECONDLIFE_USER_DIR) before LLDir is constructed.
   It is idempotent if the Java chdir already worked. Syntax-checked
   against NDK r28c + SDL3 headers, both with and without the
   wrapper-entry define; not yet linked into a viewer build.

User data (settings, logs, cache, chat logs) therefore lives under
`<filesDir>/userdata`, extracted read-only data under
`<filesDir>/viewer-data` — both app-specific, no permissions needed,
removed on uninstall.

## Build script

`android/scripts/build-apk-arm64.sh` — inputs via environment, fails
loudly on anything missing, never prints the keystore password, and
refuses a keystore inside the repo. It auto-detects a working JDK
(the stale `~/jdk` 17 in this sandbox fails with "Failed setting boot
class path"; the Gradle-provisioned JDK 21 under `~/.gradle/jdks`
works and is preferred), uses build-tools 35.0.0 / platform android-34
by default (`SL_BUILD_TOOLS`/`SL_PLATFORM` to override), builds
`viewer-data.zip` from the repo unless `SL_VIEWER_DATA_ZIP` is given
(`SL_BUILD_ASSETS=0` = no runtime data, smoke tests only), then
aapt2 → javac → d8 (`--min-api 26`) → assemble (libs + data zip
Stored, dex deflated) → `zipalign -P 16` → `apksigner` (v2+v3) →
`zipalign -c` + `apksigner verify` + `aapt2 dump badging` + sha256.

### Exact command for the final APK

```sh
cd ~/workspace/secondlife-viewer-android-port/repo
SL_NATIVE_DIR=<dir-containing-libmain.so> \
SL_APK_OUT=~/workspace/your_files/secondlife-viewer/secondlife-viewer.apk \
SL_KEYSTORE=~/workspace/secondlife-viewer-android-port/keys/secondlife-viewer.keystore \
SL_KEYSTORE_PASS_FILE=~/workspace/secondlife-viewer-android-port/keys/keystore-password.txt \
SL_FONTS_DIR=<fonts-dir> \
SL_CA_BUNDLE=<ca-bundle.crt> \
./android/scripts/build-apk-arm64.sh
```

(`SL_NATIVE_SO=<path-to-final.so>` instead of `SL_NATIVE_DIR` if the
final link produces one library under another name; it is packaged
as `libmain.so` with a warning.)

### Signing key

Own release keystore, outside the repo:
`~/workspace/secondlife-viewer-android-port/keys/secondlife-viewer.keystore`
(mode 600; password in sibling `keystore-password.txt`, mode 600 —
never commit either). Alias `secondlife-viewer`, RSA 4096, validity
10,000 days. Cert SHA-256:
`D0:08:58:7D:D6:F8:9F:CF:10:0A:D7:D1:59:71:B8:55:DD:14:47:8A:6F:D8:E8:6D:FA:FA:21:60:6A:1D:60:92`.
Every build must keep signing with this key or Android will refuse
to install updates over the previous build.

## Pipeline smoke test (2027-01-01) — NOT a deliverable

Proved end-to-end in `~/workspace/secondlife-viewer-android-port/apk-scratch/`
using the existing `libslcore.so` renamed to `libmain.so` **only** as
a packaging smoke test. That library has no `SDL_main`/newview and
cannot run as the viewer; the scratch APK
(`scratch-smoke-NOT-DELIVERABLE.apk`, 89 MB) must not be delivered
or installed as the viewer. Evidence:

- `viewer-data.zip`: 11 MB, 6,367 files, built from the repo.
- javac compiled the SDL shim + ViewerActivity + AssetExtractor
  (49 classes); d8 produced `classes.dex` (93 KB).
- APK contents: `resources.arsc` Stored, `lib/arm64-v8a/libmain.so`
  Stored, `assets/viewer-data.zip` Stored, `classes.dex` deflated.
- `zipalign -c -P 16 4`: verification successful.
- `apksigner verify`: v2 and v3 schemes true, 1 signer.
- `aapt2 dump badging`: `com.james.secondlifeviewer` versionCode 1,
  versionName `26.5.0-android1`, minSdk 26, targetSdk 34, permissions
  INTERNET + ACCESS_NETWORK_STATE only, launchable
  `com.james.secondlifeviewer.ViewerActivity`, `native-code: 'arm64-v8a'`.
- Missing-input run (no native libs) fails loudly with exit 1.

Not proven by the smoke test (phone/final-link only): SDL_main
actually starting, asset extraction on device, reflective chdir,
GLES rendering, login. The first real `libmain.so` build is a
candidate for James's phone, not a confirmed-working viewer.

> **Note:** the repo `.gitignore` pattern `build-*` matches
> `android/scripts/build-apk-arm64.sh`, so it does not show in
> `git status`. The coordinator must `git add -f
> android/scripts/build-apk-arm64.sh` (or add an exception) or the
> script will be lost.

## Open integration points for the coordinator

1. Final native lib name/shape: `libmain.so` (required, exports
   `SDL_main`); optional separate `libslcore.so`/`libSDL3.so` are
   auto-detected by ViewerActivity. Bump `versionCode`/`versionName`
   in the manifest for each shipped build (android2, ...).
2. Native entry hook: one of the three options under "How native
   code finds the data" — required before LLDir construction.
3. `lldir_linux.cpp` ANDROID fixes: `mCAFile` and `mTempDir` (above);
   `mExecutableDir` from `/proc/self/exe` is meaningless on Android
   anywhere else it is used.
4. Supply `fonts/` (`SL_FONTS_DIR`) and `ca-bundle.crt`
   (`SL_CA_BUNDLE`) at packaging time.
5. Voice: add `RECORD_AUDIO` + runtime request when voice is wired.
6. Real launcher icon to replace the SDL placeholder.
