package com.amandaus.simer.euicc;

/**
 * Clean standalone JNI wrapper for precompiled arm64-v8a `libsimer_lpac.so`.
 * Removes legacy InMemoryDexClassLoader references from Simer 1.3.3 so Flutter Android 1.3.4
 * loads `libsimer_lpac.so` directly via standard Android nativeLibraryDir.
 */
public final class LpacEngine {
    private static volatile boolean sLoaded = false;
    private static volatile String sLoadError = null;

    static {
        ensureLoaded();
    }

    private LpacEngine() {}

    private static synchronized void ensureLoaded() {
        if (sLoaded) return;
        try {
            System.loadLibrary("simer_lpac");
            sLoaded = true;
            sLoadError = null;
        } catch (Throwable t) {
            sLoaded = false;
            sLoadError = t.getClass().getSimpleName() + ": " + t.getMessage();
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
