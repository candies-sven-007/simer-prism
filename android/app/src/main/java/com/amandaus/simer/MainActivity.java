package com.amandaus.simer;

import android.app.Activity;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.content.pm.Signature;
import android.content.pm.SigningInfo;
import android.hardware.usb.UsbDevice;
import android.hardware.usb.UsbManager;
import android.net.Uri;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;

import androidx.annotation.NonNull;

import com.amandaus.simer.euicc.LpacEngine;
import com.amandaus.simer.euicc.OmapiBridge;
import com.amandaus.simer.euicc.UsbCcidTransport;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.Iterator;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/**
 * Simer Android 1.3.4 MainActivity bridging Flutter `MethodChannel("com.amandaus.simer/native")`
 * to:
 *  - OmapiBridge & UsbCcidTransport (built-in OMAPI SIM1/SIM2 + external USB CCID)
 *  - LpacEngine / libsimer_lpac.so (arm64-v8a eSIM profile management)
 *  - SimerAudioBridge (PCM16 voice audio + DTMF)
 *  - SimerVoWiFiForegroundService (Android 15 FGS + onTaskRemoved callback to Dart)
 *  - Storage Access Framework (SAF) file pickers & APK signing cert SHA-256 verification
 */
public class MainActivity extends FlutterActivity {
    private static final String TAG = "SimerMainActivity";
    private static final String CHANNEL_NAME = "com.amandaus.simer/native";
    private static final String ACTION_USB_PERMISSION = "com.amandaus.simer.USB_PERMISSION";

    private static final int REQ_SAF_OPEN = 4101;
    private static final int REQ_SAF_SAVE = 4102;

    private final Handler mMainHandler = new Handler(Looper.getMainLooper());
    private final ExecutorService mCardExecutor = Executors.newSingleThreadExecutor();

    private MethodChannel mChannel;
    private OmapiBridge mOmapiBridge;
    private SimerAudioBridge mAudioBridge;

    private MethodChannel.Result mPendingUsbPermResult;
    private MethodChannel.Result mPendingSafOpenResult;
    private MethodChannel.Result mPendingSafSaveResult;
    private byte[] mPendingSafSaveBytes;
    private boolean mUsbReceiverRegistered = false;

    private final BroadcastReceiver mUsbPermReceiver = new BroadcastReceiver() {
        @Override
        public void onReceive(Context context, Intent intent) {
            if (!ACTION_USB_PERMISSION.equals(intent.getAction())) return;
            boolean granted = intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false);
            MethodChannel.Result res = mPendingUsbPermResult;
            mPendingUsbPermResult = null;
            if (res != null) {
                res.success(granted);
            }
        }
    };

    @Override
    public void configureFlutterEngine(@NonNull FlutterEngine flutterEngine) {
        super.configureFlutterEngine(flutterEngine);

        mOmapiBridge = new OmapiBridge(getApplicationContext());
        mAudioBridge = new SimerAudioBridge(getApplicationContext());

        registerUsbReceiver();

        mChannel = new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), CHANNEL_NAME);
        mChannel.setMethodCallHandler(this::handleMethodCall);

        SimerVoWiFiForegroundService.setTaskRemovedListener(() -> mMainHandler.post(() -> {
            if (mChannel != null) {
                try {
                    mChannel.invokeMethod("onTaskRemoved", null);
                } catch (Throwable ignored) {}
            }
        }));
    }

    private void registerUsbReceiver() {
        if (mUsbReceiverRegistered) return;
        IntentFilter filter = new IntentFilter(ACTION_USB_PERMISSION);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(mUsbPermReceiver, filter, Context.RECEIVER_NOT_EXPORTED);
        } else {
            registerReceiver(mUsbPermReceiver, filter);
        }
        mUsbReceiverRegistered = true;
    }

    @Override
    protected void onDestroy() {
        SimerVoWiFiForegroundService.setTaskRemovedListener(null);
        if (mUsbReceiverRegistered) {
            try { unregisterReceiver(mUsbPermReceiver); } catch (Throwable ignored) {}
            mUsbReceiverRegistered = false;
        }
        if (mAudioBridge != null) {
            mAudioBridge.stop();
        }
        if (mOmapiBridge != null) {
            mCardExecutor.execute(() -> mOmapiBridge.shutdown());
        }
        mCardExecutor.shutdown();
        super.onDestroy();
    }

    private void handleMethodCall(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        String method = call.method;
        switch (method) {
            case "getFilesDir":
                result.success(getFilesDir().getAbsolutePath());
                return;

            case "getSigningCertSha256":
                result.success(readSigningCertSha256Hex());
                return;

            /* ==== Card Readers & Multi-AID Logical Channel Transport ==== */
            case "card.listReaders":
                mCardExecutor.execute(() -> {
                    try {
                        List<OmapiBridge.SlotInfo> slots = mOmapiBridge.discoverReaders(false);
                        List<Map<String, Object>> out = new ArrayList<>();
                        for (OmapiBridge.SlotInfo s : slots) {
                            Map<String, Object> m = new HashMap<>();
                            m.put("id", s.id);
                            m.put("name", s.displayName);
                            m.put("shortLabel", s.name);
                            m.put("subtitle", s.subtitle);
                            m.put("isUsb", s.isUsb);
                            m.put("present", s.present);
                            m.put("state", s.present ? "present" : "empty");
                            m.put("readerState", s.state.name());
                            m.put("atr", s.atrHex);
                            out.add(m);
                        }
                        postSuccess(result, out);
                    } catch (Throwable t) {
                        postError(result, "CARD_LIST_ERR", t.getMessage());
                    }
                });
                return;

            case "card.requestUsbPermission": {
                String readerId = call.argument("readerId");
                UsbCcidTransport.UsbReaderDevice dev = mOmapiBridge.findUsbDeviceById(readerId);
                UsbManager usbMgr = (UsbManager) getSystemService(Context.USB_SERVICE);
                if (dev == null || usbMgr == null) {
                    result.success(false);
                    return;
                }
                if (usbMgr.hasPermission(dev.device)) {
                    result.success(true);
                    return;
                }
                if (mPendingUsbPermResult != null) {
                    mPendingUsbPermResult.success(false);
                }
                mPendingUsbPermResult = result;
                Intent piIntent = new Intent(ACTION_USB_PERMISSION);
                piIntent.setPackage(getPackageName());
                int flags = PendingIntent.FLAG_UPDATE_CURRENT |
                        (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S ? PendingIntent.FLAG_MUTABLE : 0);
                PendingIntent pi = PendingIntent.getBroadcast(this, 0, piIntent, flags);
                usbMgr.requestPermission(dev.device, pi);
                return;
            }

            case "card.openReader": {
                String readerId = call.argument("readerId");
                mCardExecutor.execute(() -> {
                    try {
                        int h = mOmapiBridge.openCardHandle(readerId);
                        postSuccess(result, h);
                    } catch (OmapiBridge.OmapiSecurityDeniedException se) {
                        postError(result, OmapiBridge.ERR_OMAPI_SECURITY_DENIED, se.getMessage());
                    } catch (Throwable t) {
                        postError(result, "CARD_OPEN_ERR", t.getMessage());
                    }
                });
                return;
            }

            case "card.closeReader": {
                Integer handle = call.argument("handle");
                mCardExecutor.execute(() -> {
                    if (handle != null) mOmapiBridge.closeCardHandle(handle);
                    postSuccess(result, null);
                });
                return;
            }

            case "card.getAtr": {
                Integer handle = call.argument("handle");
                mCardExecutor.execute(() -> {
                    String atr = handle != null ? mOmapiBridge.getCardHandleAtr(handle) : "";
                    postSuccess(result, atr);
                });
                return;
            }

            case "card.openChannel": {
                Integer handle = call.argument("handle");
                String aidHex = call.argument("aidHex");
                mCardExecutor.execute(() -> {
                    try {
                        byte[] aid = OmapiBridge.fromHex(aidHex);
                        int ch = handle != null ? mOmapiBridge.openCardLogicalChannel(handle, aid) : -1;
                        postSuccess(result, ch);
                    } catch (OmapiBridge.OmapiSecurityDeniedException se) {
                        postError(result, OmapiBridge.ERR_OMAPI_SECURITY_DENIED, se.getMessage());
                    } catch (Throwable t) {
                        postError(result, "CARD_CH_ERR", t.getMessage());
                    }
                });
                return;
            }

            case "card.closeChannel": {
                Integer handle = call.argument("handle");
                Integer channel = call.argument("channel");
                mCardExecutor.execute(() -> {
                    if (handle != null && channel != null) {
                        mOmapiBridge.closeCardLogicalChannel(handle, channel);
                    }
                    postSuccess(result, null);
                });
                return;
            }

            case "card.transmit": {
                Integer handle = call.argument("handle");
                Integer channel = call.argument("channel");
                String apduHex = call.argument("apduHex");
                mCardExecutor.execute(() -> {
                    try {
                        byte[] tx = OmapiBridge.fromHex(apduHex);
                        int ch = channel != null ? channel : 0;
                        byte[] rx = handle != null ? mOmapiBridge.transmitCardHandle(handle, ch, tx) : null;
                        postSuccess(result, rx != null ? OmapiBridge.toHex(rx) : null);
                    } catch (OmapiBridge.OmapiSecurityDeniedException se) {
                        postError(result, OmapiBridge.ERR_OMAPI_SECURITY_DENIED, se.getMessage());
                    } catch (Throwable t) {
                        postError(result, "CARD_TX_ERR", t.getMessage());
                    }
                });
                return;
            }

            case "card.resetCard": {
                String readerId = call.argument("readerId");
                mCardExecutor.execute(() -> {
                    int rc = mOmapiBridge.resetReader(readerId);
                    postSuccess(result, rc);
                });
                return;
            }

            /* ==== LPAC eSIM Management (libsimer_lpac.so) ==== */
            case "lpac.chipInfo":
                runLpacOp(call, result, () -> LpacEngine.nativeGetChipInfo(mOmapiBridge));
                return;

            case "lpac.listProfiles":
                runLpacOp(call, result, () -> LpacEngine.nativeListProfiles(mOmapiBridge));
                return;

            case "lpac.enableProfile": {
                String iccid = strArg(call, "iccid");
                boolean refresh = boolArg(call, "refresh", true);
                runLpacOp(call, result, () -> LpacEngine.nativeEnableProfile(mOmapiBridge, iccid, refresh));
                return;
            }

            case "lpac.disableProfile": {
                String iccid = strArg(call, "iccid");
                boolean refresh = boolArg(call, "refresh", true);
                runLpacOp(call, result, () -> LpacEngine.nativeDisableProfile(mOmapiBridge, iccid, refresh));
                return;
            }

            case "lpac.deleteProfile": {
                String iccid = strArg(call, "iccid");
                runLpacOp(call, result, () -> LpacEngine.nativeDeleteProfile(mOmapiBridge, iccid));
                return;
            }

            case "lpac.setNickname": {
                String iccid = strArg(call, "iccid");
                String nickname = strArg(call, "nickname");
                runLpacOp(call, result, () -> LpacEngine.nativeSetNickname(mOmapiBridge, iccid, nickname));
                return;
            }

            case "lpac.downloadProfile": {
                String smdp = strArg(call, "smdp");
                String matchingId = strArg(call, "matchingId");
                String imei = strArg(call, "imei");
                String cc = strArg(call, "confirmCode");
                runLpacOp(call, result, () ->
                        LpacEngine.nativeDownloadProfile(mOmapiBridge, smdp, matchingId, imei, cc));
                return;
            }

            case "lpac.listNotifications":
                runLpacOp(call, result, () -> LpacEngine.nativeListNotifications(mOmapiBridge));
                return;

            case "lpac.processNotification": {
                Number seq = call.argument("seqNumber");
                boolean removeAfter = boolArg(call, "removeAfter", false);
                long seqNum = seq != null ? seq.longValue() : 0L;
                runLpacOp(call, result, () ->
                        LpacEngine.nativeProcessNotification(mOmapiBridge, seqNum, removeAfter));
                return;
            }

            case "lpac.removeNotification": {
                Number seq = call.argument("seqNumber");
                long seqNum = seq != null ? seq.longValue() : 0L;
                runLpacOp(call, result, () -> LpacEngine.nativeRemoveNotification(mOmapiBridge, seqNum));
                return;
            }

            /* ==== Voice Audio Bridge ==== */
            case "audio.listDevices":
                result.success(mAudioBridge.listDevices());
                return;

            case "audio.start": {
                int sr = intArg(call, "sampleRate", 8000);
                int inId = intArg(call, "inDevId", -1);
                int outId = intArg(call, "outDevId", -1);
                result.success(mAudioBridge.start(sr, inId, outId));
                return;
            }

            case "audio.stop":
                mAudioBridge.stop();
                result.success(null);
                return;

            case "audio.readPcm": {
                int maxSamples = intArg(call, "maxSamples", 160);
                result.success(mAudioBridge.readPcmBytes(maxSamples));
                return;
            }

            case "audio.writePcm": {
                byte[] pcmBytes = call.argument("pcmBytes");
                result.success(mAudioBridge.writePcmBytes(pcmBytes));
                return;
            }

            case "audio.setMute":
                mAudioBridge.setMute(boolArg(call, "muted", false));
                result.success(null);
                return;

            case "audio.setSpeakerphone":
                mAudioBridge.setSpeakerphone(boolArg(call, "enabled", false));
                result.success(null);
                return;

            case "audio.playDtmf":
                mAudioBridge.playDtmf(strArg(call, "digit"), intArg(call, "durationMs", 120));
                result.success(null);
                return;

            /* ==== Foreground Service (Android 15 Option 2A) ==== */
            case "fgs.start": {
                Intent i = new Intent(this, SimerVoWiFiForegroundService.class);
                i.setAction(SimerVoWiFiForegroundService.ACTION_START);
                i.putExtra(SimerVoWiFiForegroundService.EXTRA_CARRIER, strArg(call, "carrier"));
                i.putExtra(SimerVoWiFiForegroundService.EXTRA_STATUS, strArg(call, "status"));
                startForegroundService(i);
                result.success(true);
                return;
            }

            case "fgs.updateCallState": {
                Intent i = new Intent(this, SimerVoWiFiForegroundService.class);
                i.setAction(SimerVoWiFiForegroundService.ACTION_UPDATE_CALL);
                i.putExtra(SimerVoWiFiForegroundService.EXTRA_IN_CALL, boolArg(call, "inCall", false));
                i.putExtra(SimerVoWiFiForegroundService.EXTRA_INCOMING, boolArg(call, "incoming", false));
                i.putExtra(SimerVoWiFiForegroundService.EXTRA_PEER, strArg(call, "peer"));
                startService(i);
                result.success(true);
                return;
            }

            case "fgs.notifySms": {
                Intent i = new Intent(this, SimerVoWiFiForegroundService.class);
                i.setAction(SimerVoWiFiForegroundService.ACTION_NOTIFY_SMS);
                i.putExtra(SimerVoWiFiForegroundService.EXTRA_SENDER, strArg(call, "sender"));
                i.putExtra(SimerVoWiFiForegroundService.EXTRA_BODY, strArg(call, "body"));
                i.putExtra(SimerVoWiFiForegroundService.EXTRA_CARRIER, strArg(call, "carrier"));
                startService(i);
                result.success(null);
                return;
            }

            case "fgs.stop": {
                Intent i = new Intent(this, SimerVoWiFiForegroundService.class);
                i.setAction(SimerVoWiFiForegroundService.ACTION_STOP);
                startService(i);
                result.success(null);
                return;
            }

            /* ==== Android SAF File Pickers ==== */
            case "saf.openFile": {
                if (mPendingSafOpenResult != null) mPendingSafOpenResult.success(null);
                mPendingSafOpenResult = result;
                String mime = strArg(call, "mimeType");
                if (mime.isEmpty()) mime = "*/*";
                Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
                intent.addCategory(Intent.CATEGORY_OPENABLE);
                intent.setType(mime);
                startActivityForResult(intent, REQ_SAF_OPEN);
                return;
            }

            case "saf.saveFile": {
                if (mPendingSafSaveResult != null) mPendingSafSaveResult.success(null);
                mPendingSafSaveResult = result;
                mPendingSafSaveBytes = call.argument("bytes");
                String mime = strArg(call, "mimeType");
                if (mime.isEmpty()) mime = "application/octet-stream";
                String defName = strArg(call, "defaultName");
                Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT);
                intent.addCategory(Intent.CATEGORY_OPENABLE);
                intent.setType(mime);
                if (!defName.isEmpty()) {
                    intent.putExtra(Intent.EXTRA_TITLE, defName);
                }
                startActivityForResult(intent, REQ_SAF_SAVE);
                return;
            }

            default:
                result.notImplemented();
        }
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode == REQ_SAF_OPEN) {
            MethodChannel.Result res = mPendingSafOpenResult;
            mPendingSafOpenResult = null;
            if (res == null) return;
            if (resultCode != Activity.RESULT_OK || data == null || data.getData() == null) {
                res.success(null);
                return;
            }
            Uri uri = data.getData();
            try {
                File tmp = new File(getCacheDir(), "saf_import_" + System.currentTimeMillis());
                try (InputStream in = getContentResolver().openInputStream(uri);
                     OutputStream out = new FileOutputStream(tmp)) {
                    if (in == null) {
                        res.success(null);
                        return;
                    }
                    byte[] buf = new byte[8192];
                    int n;
                    while ((n = in.read(buf)) != -1) out.write(buf, 0, n);
                }
                res.success(tmp.getAbsolutePath());
            } catch (Throwable t) {
                Log.w(TAG, "SAF open copy failed", t);
                res.success(null);
            }
            return;
        }

        if (requestCode == REQ_SAF_SAVE) {
            MethodChannel.Result res = mPendingSafSaveResult;
            byte[] payload = mPendingSafSaveBytes;
            mPendingSafSaveResult = null;
            mPendingSafSaveBytes = null;
            if (res == null) return;
            if (resultCode != Activity.RESULT_OK || data == null || data.getData() == null) {
                res.success(null);
                return;
            }
            Uri uri = data.getData();
            try {
                if (payload != null) {
                    try (OutputStream out = getContentResolver().openOutputStream(uri)) {
                        if (out != null) {
                            out.write(payload);
                            out.flush();
                        }
                    }
                }
                res.success(uri.toString());
            } catch (Throwable t) {
                Log.w(TAG, "SAF save failed", t);
                res.success(null);
            }
        }
    }

    private interface LpacAction {
        String run();
    }

    private void runLpacOp(MethodCall call, MethodChannel.Result result, LpacAction action) {
        String readerId = call.argument("readerId");
        mCardExecutor.execute(() -> {
            try {
                if (!LpacEngine.isLoaded()) {
                    Map<String, Object> err = new HashMap<>();
                    err.put("ok", false);
                    err.put("error", "libsimer_lpac.so 未加载: " + LpacEngine.getLoadError());
                    postSuccess(result, err);
                    return;
                }
                if (readerId != null && !readerId.isEmpty()) {
                    mOmapiBridge.selectReaderById(readerId);
                }
                String rawJson = action.run();
                Map<String, Object> parsed = parseJsonToMap(rawJson);
                postSuccess(result, parsed);
            } catch (Throwable t) {
                Map<String, Object> err = new HashMap<>();
                err.put("ok", false);
                err.put("error", t.getClass().getSimpleName() + ": " + t.getMessage());
                postSuccess(result, err);
            }
        });
    }

    private String readSigningCertSha256Hex() {
        try {
            PackageInfo pi = getPackageManager().getPackageInfo(
                    getPackageName(), PackageManager.GET_SIGNING_CERTIFICATES);
            SigningInfo si = pi.signingInfo;
            if (si == null) return "";
            Signature[] sigs = si.hasMultipleSigners()
                    ? si.getApkContentsSigners()
                    : si.getSigningCertificateHistory();
            if (sigs == null || sigs.length == 0) return "";
            MessageDigest md = MessageDigest.getInstance("SHA-256");
            byte[] digest = md.digest(sigs[0].toByteArray());
            StringBuilder sb = new StringBuilder(64);
            for (byte b : digest) {
                sb.append(String.format(Locale.US, "%02x", b & 0xFF));
            }
            return sb.toString();
        } catch (Throwable t) {
            Log.w(TAG, "readSigningCertSha256Hex error", t);
            return "";
        }
    }

    private void postSuccess(MethodChannel.Result res, Object value) {
        mMainHandler.post(() -> res.success(value));
    }

    private void postError(MethodChannel.Result res, String code, String msg) {
        mMainHandler.post(() -> res.error(code, msg, null));
    }

    private static String strArg(MethodCall call, String key) {
        Object v = call.argument(key);
        return v != null ? v.toString() : "";
    }

    private static boolean boolArg(MethodCall call, String key, boolean fallback) {
        Object v = call.argument(key);
        return v instanceof Boolean ? (Boolean) v : fallback;
    }

    private static int intArg(MethodCall call, String key, int fallback) {
        Object v = call.argument(key);
        return v instanceof Number ? ((Number) v).intValue() : fallback;
    }

    private static Map<String, Object> parseJsonToMap(String raw) {
        Map<String, Object> fallback = new HashMap<>();
        if (raw == null || raw.trim().isEmpty()) {
            fallback.put("ok", false);
            fallback.put("error", "LPAC returned empty response");
            return fallback;
        }
        try {
            JSONObject obj = new JSONObject(raw);
            return jsonObjectToMap(obj);
        } catch (Throwable t) {
            fallback.put("ok", false);
            fallback.put("error", "LPAC invalid JSON: " + t.getMessage());
            return fallback;
        }
    }

    private static Map<String, Object> jsonObjectToMap(JSONObject obj) throws Exception {
        Map<String, Object> map = new HashMap<>();
        Iterator<String> keys = obj.keys();
        while (keys.hasNext()) {
            String k = keys.next();
            Object v = obj.get(k);
            if (v == JSONObject.NULL) {
                map.put(k, null);
            } else if (v instanceof JSONObject) {
                map.put(k, jsonObjectToMap((JSONObject) v));
            } else if (v instanceof JSONArray) {
                map.put(k, jsonArrayToList((JSONArray) v));
            } else {
                map.put(k, v);
            }
        }
        return map;
    }

    private static List<Object> jsonArrayToList(JSONArray arr) throws Exception {
        List<Object> list = new ArrayList<>(arr.length());
        for (int i = 0; i < arr.length(); i++) {
            Object v = arr.get(i);
            if (v == JSONObject.NULL) {
                list.add(null);
            } else if (v instanceof JSONObject) {
                list.add(jsonObjectToMap((JSONObject) v));
            } else if (v instanceof JSONArray) {
                list.add(jsonArrayToList((JSONArray) v));
            } else {
                list.add(v);
            }
        }
        return list;
    }
}
