# Android fallbacks for newview (arm64-v8a)

Each entry: what is unavailable on Android, what the viewer does instead
(through its existing interfaces — no silent removal, no control that
looks functional but is not), and the exact files/symbols involved.
Desktop code paths are preserved behind `#if defined(ANDROID)` /
existing platform guards.

## Voice chat (WebRTC) — unavailable
- No native WebRTC library in the Android build yet.
- `android/fallbacks/llwebrtc_android.cpp` implements the exact
  `indra/llwebrtc/llwebrtc.h` interface consumed by
  `indra/newview/llvoicewebrtc.cpp`:
  - `llwebrtc::init()` logs "voice chat is unavailable" through the
    viewer's log callback.
  - `llwebrtc::getDeviceInterface()` returns a real
    `LLWebRTCDeviceInterface` (the viewer dereferences it
    unconditionally in `LLWebRTCVoiceClient::initWebRTC`) reporting
    zero capture/render devices via `OnDevicesChanged(empty, empty)`
    and zero audio levels. No microphone is opened.
  - `llwebrtc::newPeerConnection()` returns `nullptr`, the documented
    "library not running" result; `LLVoiceWebRTCConnection` already
    handles it by starting shut down in `VOICE_STATE_CLOSED`.
- `LLWebRTCVoiceClient::isVoiceWorking()` returns `false` on Android
  (`indra/newview/llvoicewebrtc.cpp`), so call/voice controls keyed
  off it (llpanelgroup, llconversationview, llimview, llgrouplist,
  llavataractions, llvoicechannel) stay disabled.
- Compiled into `libnewview.a` by `build-viewer-libs-arm64.sh`.
- To replace with real voice: link `indra/llwebrtc/llwebrtc.cpp`
  against an Android WebRTC build and delete the fallback TU.

## Media plugins (CEF/Dullahan browser, VLC/GStreamer) — unavailable
- No CEF/Dullahan or VLC media plugin exists for Android; the plugin
  is a separate process binary (`media_plugin_cef` etc.) launched via
  llplugin.
- Existing viewer behavior already reports this honestly, no code
  change needed: `LLViewerMediaImpl::newSourceFromMediaType()`
  (`indra/newview/llviewermedia.cpp`) finds no launcher/plugin file,
  logs "Couldn't find plugin", returns `NULL`, and raises the
  `NoPlugin` notification once per MIME type. Media surfaces simply
  do not load; parcel media/streaming audio likewise have no plugin.
- Version report: `LLAppViewer::getViewerInfo()` in `indra/newview/llappviewer.cpp` reports
  `LIBCEF_VERSION`/`LIBVLC_VERSION` as "Unavailable (no ... media
  plugin on Android)" instead of a fabricated version; the
  `cef/dullahan_version.h` / `vlc/libvlc_version.h` includes are
  guarded out on Android.
- Discord rich presence is already compile-time optional upstream
  (`#ifdef LL_DISCORD` in llappviewer.cpp) and stays off.

## SLURL handoff from another instance (DBus/glib) — unavailable
- Android has no glib/DBus session bus.
- `indra/newview/llappviewerlinux.h`: `<glib.h>` include guarded out
  on Android. `indra/newview/llappviewerlinux.cpp`: the `ViewerAppAPI`
  GObject struct is under `#if LL_GLIB` (it was unconditional upstream,
  assuming glib headers).
- The existing upstream no-dbus fallback is used:
  `LLAppViewerLinux::initSLURLHandler()` and
  `sendURLToOtherInstance()` return `false` ("not implemented without
  dbus"). In-app SLURL dispatch (`llurldispatcher`) is unaffected;
  only "another process asks the running viewer to open a SLURL" does
  not exist. On Android that entry point belongs to the app layer
  (intent handling), not DBus.
- Entry point note: `llappviewerlinux.cpp` is the Android entry TU.
  It uses SDL3 `SDL_MAIN_USE_CALLBACKS` (`SDL_AppInit` /
  `SDL_AppIterate` / `SDL_AppEvent` / `SDL_AppQuit`); SDL's Android
  glue provides `SDL_main`, so there is no `main()` in newview for
  Android (the only `main()` in the tree is macOS,
  `llappviewermacosx.cpp`, excluded).
- Known gap: `LLAppViewerLinux::generateSerialNumber()` hashes the
  longest name in `/dev/disk/by-uuid/`, which does not exist on
  Android, so it hashes the empty string (same as upstream Linux with
  no UUIDs). A stable Android ID should be supplied by the app layer
  before this is relied on for machine identity.

## Physics (Havok) — open-source extensions
- Havok is proprietary/desktop; the Android build uses
  `indra/llphysicsextensionsos` (already compiled in the core libs),
  which provides `llphysicsextensions.h` for newview
  (`llappviewer.cpp`, pathfinding floaters, `llmodelpreview.cpp`).
  No newview change was needed.

## JPEG2000 (KDU) — OpenJPEG
- Kakadu is proprietary; `indra/llimagej2coj` (OpenJPEG) is the
  already-compiled backend. No newview change was needed.

## Crash reporting (BugSplat) / updater (Velopack) — not present
- BugSplat is Windows/macOS (`llappviewerwin32.cpp`,
  `llappdelegate-objc.mm`, both excluded). `LLAppViewerLinux::
  initCrashReporting()` is already a no-op upstream.
- Velopack (`llvelopack.cpp`) is DARWIN/WINDOWS-only in
  `indra/newview/CMakeLists.txt` and is excluded; Android updates go
  through the APK. `llstartup.cpp` Velopack code is already guarded
  `LL_VELOPACK && LL_WINDOWS`.

## Tracy profiler — off
- `llprofiler.cpp` (llcommon) is already excluded by the build script
  (upstream excludes it when `USE_TRACY=OFF`); `LL_PROFILE_ZONE_*`
  macros compile to no-ops. No newview change needed.

## Excluded newview TUs (documented in build-viewer-libs-arm64.sh)
- Platform: `llappviewermacosx.cpp` (DARWIN), `llappviewerwin32.cpp`
  + `llwindebug.cpp` (WINDOWS), `llvelopack.cpp` (DARWIN/WINDOWS).
- Dead upstream (not in `viewer_SOURCE_FILES` at all):
  `llcallbacklist.cpp`, `llenvadapters.cpp`, `llsrv.cpp` (includes
  nonexistent `llares.h`), `llwldaycycle.cpp` (includes nonexistent
  `llwlparammanager.h`/`llenvmanager.h`).
- `gtests/` and `tests/` are upstream test targets, not viewer TUs.
