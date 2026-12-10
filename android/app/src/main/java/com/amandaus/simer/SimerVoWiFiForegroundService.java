package com.amandaus.simer;

import android.Manifest;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.pm.ServiceInfo;
import android.os.Build;
import android.os.IBinder;
import android.os.PowerManager;
import android.util.Log;

/**
 * Android 15 (targetSdk = 35) compliant Foreground Service for Vo-WiFi Option 2A:
 *  - Baseline FGS type is strictly FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE (never MICROPHONE
 *    unless actively in a call AND RECORD_AUDIO permission is already granted).
 *  - Posts high-priority heads-up notification for incoming calls (tap to open app & answer,
 *    no invasive full-screen lockscreen hijack) and incoming SMS notifications.
 *  - On swipe-away (`onTaskRemoved`), notifies Dart to disconnect Vo-WiFi cleanly and calls stopSelf().
 */
public final class SimerVoWiFiForegroundService extends Service {
    private static final String TAG = "SimerVoWiFiFGS";

    public static final String ACTION_START = "com.amandaus.simer.FGS_START";
    public static final String ACTION_UPDATE_CALL = "com.amandaus.simer.FGS_UPDATE_CALL";
    public static final String ACTION_NOTIFY_SMS = "com.amandaus.simer.FGS_NOTIFY_SMS";
    public static final String ACTION_STOP = "com.amandaus.simer.FGS_STOP";

    public static final String EXTRA_CARRIER = "carrier";
    public static final String EXTRA_STATUS = "status";
    public static final String EXTRA_IN_CALL = "inCall";
    public static final String EXTRA_INCOMING = "incoming";
    public static final String EXTRA_PEER = "peer";
    public static final String EXTRA_SENDER = "sender";
    public static final String EXTRA_BODY = "body";

    private static final String CHANNEL_STATUS = "simer_vowifi_status";
    private static final String CHANNEL_CALL = "simer_vowifi_call";
    private static final String CHANNEL_SMS = "simer_vowifi_sms";

    private static final int NOTIF_ID_STATUS = 1001;
    private static final int NOTIF_ID_CALL = 1002;
    private static final int NOTIF_ID_SMS_BASE = 2000;

    public interface TaskRemovedListener {
        void onTaskRemoved();
    }

    private static volatile TaskRemovedListener sTaskRemovedListener;
    private int mSmsNotifSeq = 0;

    private String mCarrier = "Simer Vo-WiFi";
    private String mStatus = "Vo-WiFi 保活运行中";
    private PowerManager.WakeLock mWakeLock;

    public static void setTaskRemovedListener(TaskRemovedListener listener) {
        sTaskRemovedListener = listener;
    }

    @Override
    public void onCreate() {
        super.onCreate();
        ensureChannels();
    }

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        if (intent == null) {
            startBaselineForeground(false);
            return START_NOT_STICKY;
        }
        String action = intent.getAction();
        if (ACTION_STOP.equals(action)) {
            teardownAndStop();
            return START_NOT_STICKY;
        }

        if (ACTION_START.equals(action)) {
            String c = intent.getStringExtra(EXTRA_CARRIER);
            String s = intent.getStringExtra(EXTRA_STATUS);
            if (c != null && !c.isEmpty()) mCarrier = c;
            if (s != null && !s.isEmpty()) mStatus = s;
            acquireWakeLock();
            startBaselineForeground(false);
            return START_NOT_STICKY;
        }

        if (ACTION_UPDATE_CALL.equals(action)) {
            boolean inCall = intent.getBooleanExtra(EXTRA_IN_CALL, false);
            boolean incoming = intent.getBooleanExtra(EXTRA_INCOMING, false);
            String peer = intent.getStringExtra(EXTRA_PEER);
            if (peer == null) peer = "未知号码";

            NotificationManager nm = getSystemService(NotificationManager.class);
            if (incoming) {
                if (nm != null) {
                    nm.notify(NOTIF_ID_CALL, buildIncomingCallNotification(peer));
                }
                startBaselineForeground(false);
            } else if (inCall) {
                if (nm != null) nm.cancel(NOTIF_ID_CALL);
                mStatus = "正在通话 · " + peer;
                // Android 15 rule: ONLY add MICROPHONE type when inCall AND RECORD_AUDIO granted
                boolean canUseMic = checkSelfPermission(Manifest.permission.RECORD_AUDIO)
                        == PackageManager.PERMISSION_GRANTED;
                startBaselineForeground(canUseMic);
            } else {
                if (nm != null) nm.cancel(NOTIF_ID_CALL);
                mStatus = "Vo-WiFi 已注册";
                startBaselineForeground(false);
            }
            return START_NOT_STICKY;
        }

        if (ACTION_NOTIFY_SMS.equals(action)) {
            String sender = intent.getStringExtra(EXTRA_SENDER);
            String body = intent.getStringExtra(EXTRA_BODY);
            String carrier = intent.getStringExtra(EXTRA_CARRIER);
            NotificationManager nm = getSystemService(NotificationManager.class);
            if (nm != null) {
                int id = NOTIF_ID_SMS_BASE + ((mSmsNotifSeq++) % 20);
                nm.notify(id, buildSmsNotification(
                        sender != null ? sender : "新短信",
                        body != null ? body : "",
                        carrier != null ? carrier : mCarrier
                ));
            }
            return START_NOT_STICKY;
        }

        startBaselineForeground(false);
        return START_NOT_STICKY;
    }

    @Override
    public void onTaskRemoved(Intent rootIntent) {
        Log.i(TAG, "onTaskRemoved: notifying Dart to disconnect Vo-WiFi");
        TaskRemovedListener listener = sTaskRemovedListener;
        if (listener != null) {
            try {
                listener.onTaskRemoved();
            } catch (Throwable t) {
                Log.w(TAG, "onTaskRemoved listener error", t);
            }
        }
        teardownAndStop();
        super.onTaskRemoved(rootIntent);
    }

    @Override
    public void onDestroy() {
        releaseWakeLock();
        super.onDestroy();
    }

    private void startBaselineForeground(boolean includeMicrophone) {
        Notification notif = buildStatusNotification();
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            int fgsType = ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE;
            if (includeMicrophone) {
                fgsType |= ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE;
            }
            try {
                startForeground(NOTIF_ID_STATUS, notif, fgsType);
            } catch (SecurityException se) {
                Log.w(TAG, "FGS microphone upgrade rejected; falling back to CONNECTED_DEVICE", se);
                startForeground(NOTIF_ID_STATUS, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE);
            }
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            int fgsType = ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE;
            if (includeMicrophone && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                fgsType |= ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE;
            }
            startForeground(NOTIF_ID_STATUS, notif, fgsType);
        } else {
            startForeground(NOTIF_ID_STATUS, notif);
        }
    }

    private void teardownAndStop() {
        NotificationManager nm = getSystemService(NotificationManager.class);
        if (nm != null) {
            nm.cancel(NOTIF_ID_CALL);
        }
        releaseWakeLock();
        stopForeground(STOP_FOREGROUND_REMOVE);
        stopSelf();
    }

    private void ensureChannels() {
        NotificationManager nm = getSystemService(NotificationManager.class);
        if (nm == null) return;

        NotificationChannel statusCh = new NotificationChannel(
                CHANNEL_STATUS, "Vo-WiFi 在线状态", NotificationManager.IMPORTANCE_LOW);
        statusCh.setDescription("保持 Vo-WiFi 隧道连接与后台短信接收");
        statusCh.setShowBadge(false);
        nm.createNotificationChannel(statusCh);

        NotificationChannel callCh = new NotificationChannel(
                CHANNEL_CALL, "Vo-WiFi 来电提醒", NotificationManager.IMPORTANCE_HIGH);
        callCh.setDescription("高优先级来电横幅提醒，点击打开应用接听");
        callCh.enableVibration(true);
        nm.createNotificationChannel(callCh);

        NotificationChannel smsCh = new NotificationChannel(
                CHANNEL_SMS, "Vo-WiFi 短信提醒", NotificationManager.IMPORTANCE_HIGH);
        smsCh.setDescription("Vo-WiFi 收到新短信时推送提醒");
        nm.createNotificationChannel(smsCh);
    }

    private PendingIntent launchMainIntent(int reqCode) {
        Intent launch = new Intent(this, MainActivity.class);
        launch.addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP | Intent.FLAG_ACTIVITY_CLEAR_TOP);
        return PendingIntent.getActivity(
                this,
                reqCode,
                launch,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE
        );
    }

    private Notification buildStatusNotification() {
        return new Notification.Builder(this, CHANNEL_STATUS)
                .setContentTitle(mCarrier)
                .setContentText(mStatus)
                .setSmallIcon(android.R.drawable.stat_sys_phone_call)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setContentIntent(launchMainIntent(10))
                .build();
    }

    private Notification buildIncomingCallNotification(String peer) {
        return new Notification.Builder(this, CHANNEL_CALL)
                .setContentTitle("Vo-WiFi 来电 · " + mCarrier)
                .setContentText("来电号码: " + peer + "（点击打开接听）")
                .setSmallIcon(android.R.drawable.sym_call_incoming)
                .setCategory(Notification.CATEGORY_CALL)
                .setAutoCancel(true)
                .setOngoing(true)
                .setContentIntent(launchMainIntent(11))
                .build();
    }

    private Notification buildSmsNotification(String sender, String body, String carrier) {
        return new Notification.Builder(this, CHANNEL_SMS)
                .setContentTitle(sender + " · " + carrier)
                .setContentText(body)
                .setStyle(new Notification.BigTextStyle().bigText(body))
                .setSmallIcon(android.R.drawable.sym_action_chat)
                .setAutoCancel(true)
                .setContentIntent(launchMainIntent(12))
                .build();
    }

    private void acquireWakeLock() {
        try {
            if (mWakeLock == null) {
                PowerManager pm = (PowerManager) getSystemService(Context.POWER_SERVICE);
                if (pm != null) {
                    mWakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Simer:VoWiFiKeepAlive");
                    mWakeLock.setReferenceCounted(false);
                }
            }
            if (mWakeLock != null && !mWakeLock.isHeld()) {
                mWakeLock.acquire(12L * 60L * 60L * 1000L);
            }
        } catch (Throwable t) {
            Log.w(TAG, "WakeLock acquire warning", t);
        }
    }

    private void releaseWakeLock() {
        try {
            if (mWakeLock != null && mWakeLock.isHeld()) {
                mWakeLock.release();
            }
        } catch (Throwable ignored) {}
    }
}
