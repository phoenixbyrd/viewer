// Android startup diagnostics for the Second Life Viewer port.
//
// android1 launched to a silent black screen on James's phone: the SDL
// window is created HIDDEN and display_startup() refuses to draw or
// swap until STATE_LOGIN_SHOW calls show(), so any slow/blocked step
// in LLAppViewer::init() (which runs entirely inside SDL_AppInit,
// before the first SDL_AppIterate) presented as a black surface with
// no log James could reach. This module is the fix's diagnostic half:
//
//  - ViewerActivity creates Download/secondlife.log (MediaStore, no
//    storage permission) and passes its fd as $SL_LOG_FD.
//  - sl_android_diag_init() dup2()s that fd onto stdout+stderr before
//    viewer init. LLError always installs a stderr recorder on
//    non-Darwin, and sdl_logger() routes SDL log into LLError, so the
//    Downloads log captures viewer + SDL output from the first line.
//  - A signal handler writes the signal and a backtrace (addresses;
//    symbolicate against the unstripped libmain.so) to the same log.
//  - sl_android_status() updates a small honest status overlay in
//    ViewerActivity ("Starting…", "Creating window…", errors), hidden
//    after the first startup frame actually swaps. NULL hides it.
#pragma once

#ifdef __cplusplus
extern "C" {
#endif

// Idempotent. Call first thing in SDL_AppInit, before viewer init.
void sl_android_diag_init(void);

// Reinstall the crash handler on top of the viewer's (LLApp replaces
// it during init; android3 segfault had no backtrace). Call at
// createContext entry and other risky milestones.
void sl_android_reinstall_crash_handler(void);

// Timestamped milestone line to the log (stderr) + logcat.
void sl_android_log(const char* fmt, ...);

// Update the ViewerActivity status overlay; NULL/empty hides it.
// Safe to call from the SDL thread; no-op if JNI is unavailable.
void sl_android_status(const char* text);

#ifdef __cplusplus
}
#endif
