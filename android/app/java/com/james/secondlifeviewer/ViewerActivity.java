package com.james.secondlifeviewer;

import android.content.ContentResolver;
import android.content.pm.ActivityInfo;
import android.content.ContentUris;
import android.content.ContentValues;
import android.database.Cursor;
import android.graphics.Color;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.os.ParcelFileDescriptor;
import android.provider.MediaStore;
import android.view.Gravity;
import android.widget.FrameLayout;
import android.widget.TextView;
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
import java.io.FileOutputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Date;
import java.util.List;
import java.util.Locale;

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

    // Download/secondlife.log (android2 diagnostics): created via
    // MediaStore on API 29+ so no storage permission is needed and
    // James can open/share it from Downloads. Its fd is passed to
    // native as $SL_LOG_FD; sl_android_diag_init() dup2()s it onto
    // stdout/stderr, capturing all viewer + SDL log output.
    private static ParcelFileDescriptor sLogPfd;
    private static OutputStream sLogStream;
    private static TextView sStatusView;
    private static ViewerActivity sInstance;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        // Landscape only (android7): manifest pins sensorLandscape
        // and native sets SDL_HINT_ORIENTATIONS; request it here too
        // so nothing (SDL defaults included) puts us in portrait.
        setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE);
        sInstance = this;
        openDownloadLog();
        String version = "?";
        try {
            android.content.pm.PackageInfo info =
                    getPackageManager().getPackageInfo(getPackageName(), 0);
            version = info.versionName + " (versionCode "
                    + info.getLongVersionCode() + ")";
        } catch (Exception ignored) {
        }
        logLine("ViewerActivity.onCreate: Second Life " + version
                + " device=" + Build.MANUFACTURER + " " + Build.MODEL
                + " android=" + Build.VERSION.RELEASE
                + " sdk=" + Build.VERSION.SDK_INT);
        prepareViewerEnvironment();
        super.onCreate(savedInstanceState);
        applyImmersiveMode();
        addStatusOverlay();
        setStatus("Second Life\nStarting\u2026");
        logLine("ViewerActivity.onCreate done; SDL thread starting");
    }

    /** Honest startup status overlay; native hides it (null) after
     *  the first startup frame swaps. Callable from any thread. */
    public static void setStatus(final String text) {
        final ViewerActivity activity = sInstance;
        if (activity == null) {
            return;
        }
        activity.runOnUiThread(() -> {
            if (sStatusView == null) {
                return;
            }
            if (text == null || text.isEmpty()) {
                sStatusView.setVisibility(View.GONE);
            } else {
                sStatusView.setText(text);
                sStatusView.setVisibility(View.VISIBLE);
            }
        });
    }

    private void addStatusOverlay() {
        sStatusView = new TextView(this);
        sStatusView.setTextColor(Color.WHITE);
        sStatusView.setBackgroundColor(0xB0101418);
        sStatusView.setTextSize(16);
        sStatusView.setPadding(32, 24, 32, 24);
        FrameLayout.LayoutParams params = new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.WRAP_CONTENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.TOP | Gravity.START);
        addContentView(sStatusView, params);
    }

    static void logLine(String message) {
        Log.i(TAG, message);
        if (sLogStream != null) {
            try {
                String ts = new SimpleDateFormat("HH:mm:ss", Locale.US)
                        .format(new Date());
                sLogStream.write(("[java " + ts + "] " + message + "\n")
                        .getBytes(StandardCharsets.UTF_8));
                sLogStream.flush();
            } catch (Exception e) {
                Log.w(TAG, "log write failed", e);
            }
        }
    }

    private void openDownloadLog() {
        try {
            if (Build.VERSION.SDK_INT >= 29) {
                ContentResolver resolver = getContentResolver();
                Uri collection = MediaStore.Downloads.getContentUri(
                        MediaStore.VOLUME_EXTERNAL_PRIMARY);
                // Exactly ONE log file ever (James, android4): named
                // secondlife.log in Download, replaced each launch.
                // Query every secondlife* entry we can see (exact name,
                // MediaStore-renamed duplicates like "secondlife (1).log",
                // stray .txt variants), reuse the exact-name entry by
                // truncating it, and delete all the others. Inserting a
                // fresh entry each launch is what produced duplicates
                // when the old delete silently missed.
                Uri uri = null;
                try (Cursor cursor = resolver.query(collection,
                        new String[]{MediaStore.Downloads._ID,
                                MediaStore.Downloads.DISPLAY_NAME,
                                MediaStore.Downloads.RELATIVE_PATH},
                        MediaStore.Downloads.DISPLAY_NAME + " LIKE ?",
                        new String[]{"secondlife%"}, null)) {
                    if (cursor != null) {
                        while (cursor.moveToNext()) {
                            Uri candidate = ContentUris.withAppendedId(
                                    collection, cursor.getLong(0));
                            String name = cursor.getString(1);
                            String rel = cursor.getString(2);
                            boolean inDownloads = rel != null && rel.startsWith(
                                    Environment.DIRECTORY_DOWNLOADS);
                            if (uri == null && inDownloads
                                    && "secondlife.log".equals(name)) {
                                uri = candidate; // reuse + truncate below
                            } else if (inDownloads && name != null
                                    && name.toLowerCase(Locale.US)
                                            .startsWith("secondlife")) {
                                resolver.delete(candidate, null, null);
                            }
                        }
                    }
                }
                if (uri == null) {
                    ContentValues values = new ContentValues();
                    values.put(MediaStore.Downloads.DISPLAY_NAME, "secondlife.log");
                    values.put(MediaStore.Downloads.MIME_TYPE,
                            "application/octet-stream");
                    values.put(MediaStore.Downloads.RELATIVE_PATH,
                            Environment.DIRECTORY_DOWNLOADS);
                    uri = resolver.insert(collection, values);
                    if (uri == null) {
                        throw new IllegalStateException(
                                "MediaStore insert returned null");
                    }
                }
                // "wt" truncates: new log replaces old, same single file.
                sLogPfd = resolver.openFileDescriptor(uri, "wt");
            } else {
                File dir = getExternalFilesDir(null);
                File log = new File(dir, "secondlife.log");
                sLogPfd = ParcelFileDescriptor.open(log,
                        ParcelFileDescriptor.MODE_CREATE
                                | ParcelFileDescriptor.MODE_TRUNCATE
                                | ParcelFileDescriptor.MODE_WRITE_ONLY);
            }
            if (sLogPfd == null) {
                throw new IllegalStateException("no log fd");
            }
            // Native dup2()s this fd onto stdout/stderr. Keep our own
            // stream on a dup so Java milestones interleave in order.
            int fd = sLogPfd.detachFd();
            ParcelFileDescriptor dup = ParcelFileDescriptor.fromFd(fd);
            sLogStream = new FileOutputStream(dup.getFileDescriptor());
            Os.setenv("SL_LOG_FD", Integer.toString(fd), true);
            logLine("log opened: Download/secondlife.log fd=" + fd);
        } catch (Throwable t) {
            // Diagnostics must never block startup.
            Log.e(TAG, "cannot open Download/secondlife.log", t);
        }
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
        long startMs = System.currentTimeMillis();
        logLine("extracting viewer data\u2026");
        File dataDir = AssetExtractor.ensureExtracted(this);
        logLine("viewer data ready in "
                + (System.currentTimeMillis() - startMs) + " ms: " + dataDir
                + " settings_files.xml="
                + new File(dataDir, "app_settings/settings_files.xml").exists()
                + " panel_login.xml="
                + new File(dataDir, "skins/default/xui/en/panel_login.xml").exists()
                // android2: logcontrol.xml parse error on a packaged-valid
                // file; log its extracted size (upstream: 2321 bytes) to
                // rule truncated extraction in or out.
                + " logcontrol.xml="
                + new File(dataDir, "app_settings/logcontrol.xml").length());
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
            // Stable per-app/device id for LLMachineID (was all-zero:
            // no MAC/serial on Android). ANDROID_ID needs no permission;
            // native hashes it, the raw value is never logged.
            String androidId = android.provider.Settings.Secure.getString(
                    getContentResolver(),
                    android.provider.Settings.Secure.ANDROID_ID);
            if (androidId != null && !androidId.isEmpty()) {
                Os.setenv("SL_ANDROID_ID", androidId, true);
            }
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
            // ANGLE (GLES-over-Vulkan) drop-in, android5: if ANGLE
            // libraries are bundled in the APK native lib dir, publish
            // their paths so native init_sdl() points SDL's EGL/OpenGL
            // library hints at ANGLE instead of the device driver.
            // Absent (current builds), native EGL is used.
            String nativeDir = getApplicationInfo().nativeLibraryDir;
            File angleEgl = new File(nativeDir, "libEGL_angle.so");
            File angleGles = new File(nativeDir, "libGLESv2_angle.so");
            if (angleEgl.exists() && angleGles.exists()) {
                Os.setenv("SL_ANGLE_EGL", angleEgl.getAbsolutePath(), true);
                Os.setenv("SL_ANGLE_GLES", angleGles.getAbsolutePath(), true);
                logLine("ANGLE libraries bundled: " + angleEgl
                        + " / " + angleGles);
            } else {
                logLine("ANGLE not bundled; native EGL/GLES");
            }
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
