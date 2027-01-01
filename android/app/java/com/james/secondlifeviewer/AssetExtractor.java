package com.james.secondlifeviewer;

import android.content.Context;
import android.content.pm.PackageInfo;
import android.content.res.AssetFileDescriptor;
import android.os.Build;
import android.util.Log;

import java.io.BufferedOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.zip.ZipEntry;
import java.util.zip.ZipInputStream;

/**
 * First-run extraction of the viewer's read-only runtime data.
 *
 * The APK carries a single stored (uncompressed-in-APK) asset,
 * {@code assets/viewer-data.zip}, whose contents are the viewer's
 * install tree exactly as LLDir expects it under its read-only data
 * dir: {@code app_settings/}, {@code skins/}, {@code character/},
 * {@code res/}, {@code res-sdl/}, {@code featuretable_linux.txt}
 * (and {@code fonts/} / {@code ca-bundle.crt} when the packaging step
 * supplies them). See android/docs/PACKAGING.md for the inventory.
 *
 * Extraction target is {@code <filesDir>/viewer-data}. A stamp file
 * recording the app versionCode and the zip length decides whether
 * extraction is needed, so it runs on first launch and after every
 * update that changes the packaged data, and is a no-op otherwise.
 *
 * Extraction is done into a sibling temp directory and renamed into
 * place, so an interrupted first run never leaves a half-extracted
 * tree that later launches would trust.
 */
final class AssetExtractor {
    private static final String TAG = "SLViewerAssets";
    static final String ASSET_ZIP = "viewer-data.zip";
    static final String DATA_DIR_NAME = "viewer-data";
    private static final String STAMP_NAME = ".viewer-data-stamp";

    private AssetExtractor() {
    }

    /**
     * Ensures {@code <filesDir>/viewer-data} matches the packaged zip
     * and returns that directory. Returns the directory even if the
     * APK carries no asset zip (packaging smoke tests), logging loudly;
     * the native viewer will then fail on its own missing-file errors
     * rather than here.
     */
    static File ensureExtracted(Context context) {
        File filesDir = context.getFilesDir();
        File dataDir = new File(filesDir, DATA_DIR_NAME);
        String wantStamp = stampFor(context);
        if (wantStamp == null) {
            Log.e(TAG, "APK has no assets/" + ASSET_ZIP
                    + " — viewer runtime data is NOT packaged");
            //noinspection ResultOfMethodCallIgnored
            dataDir.mkdirs();
            return dataDir;
        }
        File stampFile = new File(dataDir, STAMP_NAME);
        if (dataDir.isDirectory() && wantStamp.equals(readStamp(stampFile))) {
            return dataDir;
        }

        Log.i(TAG, "Extracting viewer runtime data (" + wantStamp + ")");
        long startMs = System.currentTimeMillis();
        File tmpDir = new File(filesDir, DATA_DIR_NAME + ".new");
        try {
            deleteRecursively(tmpDir);
            if (!tmpDir.mkdirs()) {
                throw new IOException("cannot create " + tmpDir);
            }
            int files = unzipAsset(context, tmpDir);
            // Directories LLDir expects to exist even when the repo
            // ships no content for them yet.
            //noinspection ResultOfMethodCallIgnored
            new File(tmpDir, "local_assets").mkdirs();
            //noinspection ResultOfMethodCallIgnored
            new File(tmpDir, "help").mkdirs();
            Files.write(new File(tmpDir, STAMP_NAME).toPath(),
                    wantStamp.getBytes(StandardCharsets.UTF_8));
            deleteRecursively(dataDir);
            if (!tmpDir.renameTo(dataDir)) {
                throw new IOException("cannot rename " + tmpDir + " to " + dataDir);
            }
            Log.i(TAG, "Extracted " + files + " files in "
                    + (System.currentTimeMillis() - startMs) + " ms to " + dataDir);
        } catch (IOException e) {
            Log.e(TAG, "Viewer data extraction failed", e);
            // Leave whatever was there before; native startup errors
            // will name the missing files.
            //noinspection ResultOfMethodCallIgnored
            dataDir.mkdirs();
        }
        return dataDir;
    }

    /** versionCode + packaged zip length, or null if no zip is packaged. */
    private static String stampFor(Context context) {
        long zipLength;
        try (AssetFileDescriptor fd = context.getAssets().openFd(ASSET_ZIP)) {
            zipLength = fd.getLength();
        } catch (IOException e) {
            // openFd only works for stored assets; fall back to listing.
            try {
                String[] names = context.getAssets().list("");
                boolean present = false;
                if (names != null) {
                    for (String name : names) {
                        if (ASSET_ZIP.equals(name)) {
                            present = true;
                            break;
                        }
                    }
                }
                if (!present) {
                    return null;
                }
                zipLength = -1;
            } catch (IOException e2) {
                return null;
            }
        }
        long versionCode = 0;
        try {
            PackageInfo info = context.getPackageManager()
                    .getPackageInfo(context.getPackageName(), 0);
            versionCode = Build.VERSION.SDK_INT >= 28
                    ? info.getLongVersionCode()
                    : info.versionCode;
        } catch (Exception e) {
            Log.w(TAG, "cannot read versionCode", e);
        }
        return "v" + versionCode + "-" + zipLength;
    }

    private static String readStamp(File stampFile) {
        try {
            return new String(Files.readAllBytes(stampFile.toPath()),
                    StandardCharsets.UTF_8).trim();
        } catch (IOException e) {
            return null;
        }
    }

    private static int unzipAsset(Context context, File destDir) throws IOException {
        String destPrefix = destDir.getCanonicalPath() + File.separator;
        int files = 0;
        byte[] buffer = new byte[64 * 1024];
        try (InputStream raw = context.getAssets().open(ASSET_ZIP);
             ZipInputStream zip = new ZipInputStream(raw)) {
            ZipEntry entry;
            while ((entry = zip.getNextEntry()) != null) {
                File out = new File(destDir, entry.getName());
                if (!out.getCanonicalPath().startsWith(destPrefix)) {
                    throw new IOException("zip entry escapes data dir: " + entry.getName());
                }
                if (entry.isDirectory()) {
                    //noinspection ResultOfMethodCallIgnored
                    out.mkdirs();
                } else {
                    File parent = out.getParentFile();
                    if (parent != null) {
                        //noinspection ResultOfMethodCallIgnored
                        parent.mkdirs();
                    }
                    try (OutputStream os = new BufferedOutputStream(
                            new FileOutputStream(out))) {
                        int n;
                        while ((n = zip.read(buffer)) > 0) {
                            os.write(buffer, 0, n);
                        }
                    }
                    files++;
                }
                zip.closeEntry();
            }
        }
        return files;
    }

    private static void deleteRecursively(File file) throws IOException {
        if (!file.exists()) {
            return;
        }
        File[] children = file.listFiles();
        if (children != null) {
            for (File child : children) {
                deleteRecursively(child);
            }
        }
        if (!file.delete()) {
            throw new IOException("cannot delete " + file);
        }
    }
}
