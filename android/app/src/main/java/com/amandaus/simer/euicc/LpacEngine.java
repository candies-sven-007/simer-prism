package com.amandaus.simer.euicc;

import android.content.Context;
import android.text.TextUtils;

import com.amandaus.simer.core.SimerBridge;

import java.io.File;

public final class LpacEngine {
    private static volatile boolean sLoaded = false;
    private static volatile String sLoadError = null;

    static {
        ensureLoaded();
    }

    private LpacEngine() {}

    /**
     * LpacEngine lives inside encrypted InMemoryDexClassLoader whose default nativeLibraryDirectories
     * only contain [/system/lib64, /system_ext/lib64]. Load libsimer_lpac.so by absolute path from
     * the app's nativeLibraryDir via System.load() so JNI_OnLoad binds directly to this ClassLoader.
     */
    private static synchronized void ensureLoaded() {
        if (sLoaded) return;
        Throwable lastErr = null;

        // 1. Primary: absolute path from ApplicationInfo.nativeLibraryDir
        try {
            Context ctx = EasyEuiccLauncher.getAppContext();
            if (ctx != null && ctx.getApplicationInfo() != null) {
                String libDir = ctx.getApplicationInfo().nativeLibraryDir;
                if (!TextUtils.isEmpty(libDir)) {
                    File so = new File(libDir, "libsimer_lpac.so");
                    if (so.isFile()) {
                        System.load(so.getAbsolutePath());
                        sLoaded = true;
                        sLoadError = null;
                        return;
                    }
                }
            }
        } catch (Throwable t) {
            lastErr = t;
        }

        // 2. Fallback: derive lib/arm64 beside base.apk
        try {
            String apk = SimerBridge.getApkHint();
            if (!TextUtils.isEmpty(apk)) {
                File parent = new File(apk).getParentFile();
                if (parent != null) {
                    String[] rels = { "lib/arm64/libsimer_lpac.so", "lib/arm64-v8a/libsimer_lpac.so" };
                    for (String rel : rels) {
                        File so = new File(parent, rel);
                        if (so.isFile()) {
                            System.load(so.getAbsolutePath());
                            sLoaded = true;
                            sLoadError = null;
                            return;
                        }
                    }
                }
            }
        } catch (Throwable t) {
            lastErr = t;
        }

        // 3. Final fallback: standard loadLibrary
        try {
            System.loadLibrary("simer_lpac");
            sLoaded = true;
            sLoadError = null;
        } catch (Throwable t) {
            lastErr = t;
            sLoaded = false;
            sLoadError = lastErr.getClass().getSimpleName() + ": " + lastErr.getMessage();
        }
    }

    public static boolean isLoaded() {
        if (!sLoaded) {
            ensureLoaded();
        }
        return sLoaded;
    }

    public static String getLoadError() {
        return sLoadError;
    }

    public static native String nativeGetChipInfo(LpacBridge bridge);
    public static native String nativeListProfiles(LpacBridge bridge);
    public static native String nativeEnableProfile(LpacBridge bridge, String iccid, boolean refresh);
    public static native String nativeDisableProfile(LpacBridge bridge, String iccid, boolean refresh);
    public static native String nativeDeleteProfile(LpacBridge bridge, String iccid);
    public static native String nativeSetNickname(LpacBridge bridge, String iccid, String nickname);
    public static native String nativeListNotifications(LpacBridge bridge);
    public static native String nativeProcessNotification(LpacBridge bridge, long seqNumber, boolean removeAfter);
    public static native String nativeRemoveNotification(LpacBridge bridge, long seqNumber);
    public static native String nativeDiscoverSmds(LpacBridge bridge, String smds, String imei);
    public static native String nativeDownloadProfile(
            LpacBridge bridge, String smdp, String matchingId, String imei, String confirmCode);
}
