// Native entry wrapper for the Second Life Viewer Android port.
//
// ViewerActivity (Java) extracts the runtime data and sets HOME /
// SECONDLIFE_USER_DIR / TMPDIR / SL_VIEWER_DATA_DIR before SDLActivity
// loads libmain.so and runs SDL_main, but android.system.Os has no
// public chdir(), and LLDir_Linux takes its read-only data dir from
// the current working directory. So ONE of these integration points
// is REQUIRED before LLDir is constructed (see PACKAGING.md):
//   (a) link this file with SL_ANDROID_USE_WRAPPER_ENTRY and expose
//       the viewer entry as viewer_main(), or
//   (b) call sl_android_prepare_environment() first thing in the
//       existing SDL_main, or
//   (c) patch lldir_linux.cpp under ANDROID to take mAppRODataDir
//       from $SL_VIEWER_DATA_DIR (then this file is unnecessary).
// sl_android_prepare_environment() is idempotent and safe to call
// even if the Java reflective chdir already worked.
//
// Integration contract (see android/docs/PACKAGING.md):
//   - libmain.so exports SDL_main (SDLActivity.getMainFunction()).
//   - cwd at SDL_main entry is <filesDir>/viewer-data, the LLDir
//     read-only data dir containing app_settings/, skins/, etc.
//   - $SECONDLIFE_USER_DIR and $HOME point inside app-specific storage.

#include <cstdlib>
#include <cstring>
#include <string>
#include <unistd.h>

#include <SDL3/SDL.h>

extern "C" {

// Re-assert the environment ViewerActivity set up, deriving paths from
// SDL's internal storage path (the app files dir) if the Java side did
// not run. Returns 0 on success.
int sl_android_prepare_environment()
{
    const char* internal = SDL_GetAndroidInternalStoragePath();
    if (!internal || !*internal)
    {
        SDL_Log("sl_android: no internal storage path");
        return -1;
    }
    const std::string files_dir(internal);
    const char* env_data_dir = getenv("SL_VIEWER_DATA_DIR");
    const std::string data_dir = (env_data_dir && *env_data_dir)
        ? env_data_dir
        : files_dir + "/viewer-data";
    const std::string user_dir = files_dir + "/userdata";

    if (!getenv("HOME"))
    {
        setenv("HOME", files_dir.c_str(), 1);
    }
    if (!getenv("SECONDLIFE_USER_DIR"))
    {
        setenv("SECONDLIFE_USER_DIR", user_dir.c_str(), 1);
    }
    if (chdir(data_dir.c_str()) != 0)
    {
        SDL_Log("sl_android: chdir(%s) failed", data_dir.c_str());
        return -1;
    }
    return 0;
}

} // extern "C"

#ifdef SL_ANDROID_USE_WRAPPER_ENTRY
// The coordinator provides the real viewer entry under this name.
extern "C" int viewer_main(int argc, char* argv[]);

extern "C" int SDL_main(int argc, char* argv[])
{
    sl_android_prepare_environment();
    return viewer_main(argc, argv);
}
#endif
