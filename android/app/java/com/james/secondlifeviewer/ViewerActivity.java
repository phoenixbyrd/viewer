package com.james.secondlifeviewer;

import android.os.Build;
import android.os.Bundle;
import android.system.ErrnoException;
import android.system.Os;
import android.util.Log;
import android.view.View;
import android.view.Window;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.WindowManager;

import org.libsdl.app.SDLActivity;

import java.io.File;
import java.util.ArrayList;
import java.util.List;

/**
 * Launcher activity for the Second Life Viewer Android port.
 *
 * SDLActivity (org.libsdl.app, from the pinned SDL3 3.2.24 sources —
 * see android/docs/PACKAGING.md) does the heavy lifting: it loads the
 * native libraries named by {@link #getLibraries()}, creates the SDL
 * surface, and runs {@code SDL_main} from the last library on its own
 * thread. This subclass adds only what the viewer needs before that
 * happens:
 *
 * <ol>
 *   <li>Extract the read-only runtime data (app_settings, skins,
 *       character, ...) from the APK into app-specific storage.</li>
 *   <li>Point the process at it the way the viewer's Linux directory
 *       code (indra/llfilesystem/lldir_linux.cpp) expects: LLDir takes
 *       its read-only data dir from the current working directory
 *       (unless APP_RO_DATA_DIR was compiled in) and derives
 *       app_settings/, skins/, character/, fonts/ from it, so the
 *       extracted tree is published as $SL_VIEWER_DATA_DIR and chdir
 *       is attempted here and guaranteed by the native entry hook
 *       (android/app/native/sl_android_entry.cpp). The per-user dir
 *       comes from
 *       $SECONDLIFE_USER_DIR (initAppDirs("SecondLife") upper-cases
 *       the app name), falling back to $HOME/.secondlife — neither
 *       exists by default on Android, so both are set here, along
 *       with TMPDIR. All of this must happen before super.onCreate(),
 *       which loads the native libraries and starts SDL_main.</li>
 *   <li>Immersive landscape presentation (the manifest pins
 *       sensorLandscape; system bars are hidden here and re-hidden
 *       whenever focus returns).</li>
 * </ol>
 */
public class ViewerActivity extends SDLActivity {
    private static final String TAG = "SLViewer";

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        prepareViewerEnvironment();
        super.onCreate(savedInstanceState);
        applyImmersiveMode();
    }

    @Override
    public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (hasFocus) {
            applyImmersiveMode();
        }
    }

    /**
     * Native libraries to load, in order. The final viewer library is
     * always libmain.so (SDL convention) and must stay last:
     * SDLActivity.getMainSharedObject() runs SDL_main from the last
     * entry. SDL3 is currently linked statically into the viewer
     * library (deps build produces libSDL3.a), so there is normally
     * no libSDL3.so to load; if the coordinator instead ships SDL3
     * and/or the core as separate shared libraries, they are picked
     * up automatically when present in the APK, in dependency order.
     */
    @Override
    protected String[] getLibraries() {
        String nativeDir = getApplicationInfo().nativeLibraryDir;
        List<String> libraries = new ArrayList<>();
        if (new File(nativeDir, "libSDL3.so").exists()
                || apkContainsLibrary("libSDL3.so")) {
            libraries.add("SDL3");
        }
        if (new File(nativeDir, "libslcore.so").exists()
                || apkContainsLibrary("libslcore.so")) {
            libraries.add("slcore");
        }
        libraries.add("main");
        Log.i(TAG, "Native libraries: " + libraries);
        return libraries.toArray(new String[0]);
    }

    /**
     * With extractNativeLibs=false the libraries are not unpacked to
     * nativeLibraryDir, so existence there is not the whole story;
     * also check the APK itself. System.loadLibrary() (used by
     * SDL.loadLibrary) resolves either way.
     */
    private boolean apkContainsLibrary(String fileName) {
        String apk = getApplicationInfo().sourceDir;
        if (apk == null) {
            return false;
        }
        try (java.util.zip.ZipFile zip = new java.util.zip.ZipFile(apk)) {
            return zip.getEntry("lib/arm64-v8a/" + fileName) != null;
        } catch (Exception e) {
            Log.w(TAG, "cannot inspect APK for " + fileName, e);
            return false;
        }
    }

    private void prepareViewerEnvironment() {
        File dataDir = AssetExtractor.ensureExtracted(this);
        File filesDir = getFilesDir();
        File userDir = new File(filesDir, "userdata");
        File tmpDir = new File(getCacheDir(), "tmp");
        //noinspection ResultOfMethodCallIgnored
        userDir.mkdirs();
        //noinspection ResultOfMethodCallIgnored
        tmpDir.mkdirs();
        try {
            Os.setenv("HOME", filesDir.getAbsolutePath(), true);
            // LLDir_Linux::initAppDirs("SecondLife") reads
            // $SECONDLIFE_USER_DIR for the per-user app dir (settings,
            // logs, cache live under it).
            Os.setenv("SECONDLIFE_USER_DIR", userDir.getAbsolutePath(), true);
            Os.setenv("TMPDIR", tmpDir.getAbsolutePath(), true);
            // LLDir_Linux takes mAppRODataDir (and therefore
            // app_settings/, skins/, character/, fonts/) from cwd.
            // android.system.Os has no public chdir(), so publish the
            // data dir for the native entry hook
            // (sl_android_prepare_environment(), see
            // android/app/native/sl_android_entry.cpp and
            // android/docs/PACKAGING.md) and also try the hidden
            // Os.chdir reflectively — if that works on this device,
            // cwd is already correct before libmain.so loads; if not,
            // the native hook chdirs before LLDir is constructed.
            Os.setenv("SL_VIEWER_DATA_DIR", dataDir.getAbsolutePath(), true);
            boolean chdirOk = tryReflectiveChdir(dataDir.getAbsolutePath());
            Log.i(TAG, "Viewer data dir: " + dataDir
                    + ", user dir: " + userDir
                    + ", reflective chdir: " + chdirOk);
        } catch (ErrnoException e) {
            Log.e(TAG, "Failed to prepare viewer environment", e);
        }
    }

    /** Best-effort chdir via the non-SDK Os.chdir; never fatal. */
    private boolean tryReflectiveChdir(String path) {
        try {
            java.lang.reflect.Method chdir =
                    Os.class.getMethod("chdir", String.class);
            chdir.invoke(null, path);
            return true;
        } catch (Throwable t) {
            Log.w(TAG, "Os.chdir unavailable (" + t
                    + "); native entry hook must chdir to " + path);
            return false;
        }
    }

    private void applyImmersiveMode() {
        Window window = getWindow();
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        if (Build.VERSION.SDK_INT >= 30) {
            window.setDecorFitsSystemWindows(false);
            WindowInsetsController controller = window.getInsetsController();
            if (controller != null) {
                controller.hide(WindowInsets.Type.statusBars()
                        | WindowInsets.Type.navigationBars());
                controller.setSystemBarsBehavior(
                        WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
            }
        } else {
            //noinspection deprecation
            window.getDecorView().setSystemUiVisibility(
                    View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
                            | View.SYSTEM_UI_FLAG_FULLSCREEN
                            | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
                            | View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                            | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
                            | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION);
        }
    }
}
