package com.amandaus.simer.euicc;

import android.content.Context;
import android.content.pm.PackageManager;
import android.hardware.usb.UsbManager;
import android.se.omapi.Channel;
import android.se.omapi.Reader;
import android.se.omapi.SEService;
import android.se.omapi.Session;
import android.util.Log;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.security.KeyStore;
import java.security.cert.Certificate;
import java.security.cert.CertificateException;
import java.security.cert.CertificateFactory;
import java.security.cert.X509Certificate;
import java.util.ArrayList;
import java.util.Collection;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.NoSuchElementException;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executor;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;

import javax.net.ssl.HttpsURLConnection;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLSocketFactory;
import javax.net.ssl.TrustManager;
import javax.net.ssl.TrustManagerFactory;
import javax.net.ssl.X509TrustManager;

/**
 * Unified LpacBridge + Multi-AID USIM Card Bridge supporting BOTH:
 *  1) External USB CCID Smartcard Readers (Generic EMV / Alcor / ACS / ESTK USB — zero ARA-M needed)
 *  2) Built-in OMAPI SIM slots (SIM1 / SIM2 — supports both ISD-R for LPAC and multi-AID logical
 *     channels such as USIM A0000000871002 for Vo-WiFi Option 1B, surfacing structured
 *     OMAPI_SECURITY_DENIED when regular SIMs or unconfigured eSTK cards deny access).
 */
public final class OmapiBridge implements LpacBridge {
    private static final String TAG = "SimerCardBridge";

    public static final String ERR_OMAPI_SECURITY_DENIED = "OMAPI_SECURITY_DENIED";

    public static final byte[] ISDR_AID = new byte[] {
            (byte) 0xA0, 0x00, 0x00, 0x05, 0x59, 0x10, 0x10, (byte) 0xFF,
            (byte) 0xFF, (byte) 0xFF, (byte) 0xFF, (byte) 0x89, 0x00, 0x00, 0x01, 0x00
    };

    public static final class OmapiSecurityDeniedException extends RuntimeException {
        public final String errorCode;

        public OmapiSecurityDeniedException(String message, Throwable cause) {
            super(message, cause);
            this.errorCode = ERR_OMAPI_SECURITY_DENIED;
        }
    }

    public enum ReaderState {
        READY_EUICC,
        USB_NEED_PERMISSION,
        NO_CARD,
        NON_EUICC_SIM,
        LOCKED_OR_REGULAR
    }

    public static final class SlotInfo {
        public final String id;
        public final String name;
        public final String displayName;
        public final String subtitle;
        public final boolean isUsb;
        public final boolean present;
        public final ReaderState state;
        public final String atrHex;
        public final UsbCcidTransport.UsbReaderDevice usbDevice;

        public SlotInfo(String id, String name, String displayName, String subtitle,
                        boolean isUsb, boolean present, ReaderState state,
                        String atrHex, UsbCcidTransport.UsbReaderDevice usbDevice) {
            this.id = id;
            this.name = name;
            this.displayName = displayName;
            this.subtitle = subtitle;
            this.isUsb = isUsb;
            this.present = present;
            this.state = state;
            this.atrHex = atrHex != null ? atrHex : "";
            this.usbDevice = usbDevice;
        }
    }

    private static final class CardHandle {
        final int id;
        final String readerId;
        final boolean isUsb;
        final Session omapiSession;
        final UsbCcidTransport usbTransport;
        final String atrHex;
        final Map<Integer, Channel> omapiChannels = new ConcurrentHashMap<>();
        final AtomicInteger nextChannelId = new AtomicInteger(1);

        CardHandle(int id, String readerId, boolean isUsb, Session session,
                   UsbCcidTransport usb, String atrHex) {
            this.id = id;
            this.readerId = readerId;
            this.isUsb = isUsb;
            this.omapiSession = session;
            this.usbTransport = usb;
            this.atrHex = atrHex != null ? atrHex : "";
        }
    }

    private final Context mContext;
    private final Executor mExecutor = Executors.newSingleThreadExecutor();
    private final UsbCcidTransport mUsbTransport;
    private final AtomicInteger mHandleSeq = new AtomicInteger(1);
    private final Map<Integer, CardHandle> mCardHandles = new ConcurrentHashMap<>();

    private volatile SEService mService;
    private volatile String mSelectedReaderId = "";
    private volatile String mSelectedShortLabel = "自动检测";
    private volatile String mSelectedDisplayName = "正在检测读卡器";
    private volatile boolean mSelectedIsUsb = false;
    private volatile UsbCcidTransport.UsbReaderDevice mSelectedUsbDevice = null;

    private volatile Session mSession;
    private volatile Channel mChannel;
    private volatile String mLastAtrHex = "";
    private volatile String mLastError = "";
    private volatile int mLastHttpCode = 0;
    private volatile String mLastHttpErrorKind = "";
    private volatile String mLastHttpUrl = "";
    private volatile SSLSocketFactory mGsmaSslFactory;

    public OmapiBridge(Context context) {
        this.mContext = context.getApplicationContext();
        this.mUsbTransport = new UsbCcidTransport(this.mContext);
    }

    public String getSelectedReaderId() {
        return mSelectedReaderId;
    }

    public String getSelectedReaderName() {
        return mSelectedShortLabel;
    }

    public String getSelectedDisplayName() {
        return mSelectedDisplayName;
    }

    public boolean isUsingUsbReader() {
        return mSelectedIsUsb;
    }

    public void selectSlot(SlotInfo slot) {
        if (slot == null) return;
        this.mSelectedReaderId = slot.id;
        this.mSelectedShortLabel = slot.name;
        this.mSelectedDisplayName = slot.displayName;
        this.mSelectedIsUsb = slot.isUsb;
        this.mSelectedUsbDevice = slot.usbDevice;
    }

    public synchronized void selectReaderById(String readerId) {
        if (readerId == null || readerId.trim().isEmpty()) return;
        String clean = normalizeReaderId(readerId);
        if (clean.startsWith("USB:")) {
            this.mSelectedReaderId = clean;
            this.mSelectedShortLabel = "USB";
            this.mSelectedDisplayName = "USB 读卡器";
            this.mSelectedIsUsb = true;
            this.mSelectedUsbDevice = findUsbDeviceById(clean);
            if (this.mSelectedUsbDevice != null) {
                this.mSelectedDisplayName = this.mSelectedUsbDevice.displayName;
            }
        } else {
            this.mSelectedReaderId = clean;
            this.mSelectedShortLabel = clean;
            this.mSelectedDisplayName = "内置卡槽 " + clean;
            this.mSelectedIsUsb = false;
            this.mSelectedUsbDevice = null;
        }
    }

    public UsbCcidTransport.UsbReaderDevice findUsbDeviceById(String readerId) {
        if (readerId == null) return null;
        for (UsbCcidTransport.UsbReaderDevice u : UsbCcidTransport.findCcidDevices(mContext)) {
            if (u.deviceKey.equalsIgnoreCase(readerId)) {
                return u;
            }
        }
        return null;
    }

    private static String normalizeReaderId(String raw) {
        String s = raw.trim();
        if (s.regionMatches(true, 0, "OMAPI:", 0, 6)) {
            return s.substring(6).trim();
        }
        return s;
    }

    public String getLastAtrHex() {
        return mLastAtrHex;
    }

    public int getLastHttpCode() {
        return mLastHttpCode;
    }

    public String getLastHttpErrorKind() {
        return mLastHttpErrorKind;
    }

    public String getLastHttpUrl() {
        return mLastHttpUrl;
    }

    public void resetHttpStatus() {
        mLastHttpCode = 0;
        mLastHttpErrorKind = "";
        mLastHttpUrl = "";
    }

    public String getLastError() {
        return mLastError;
    }

    public synchronized boolean ensureConnected() {
        if (mService != null && mService.isConnected()) {
            return true;
        }
        CountDownLatch latch = new CountDownLatch(1);
        try {
            mService = new SEService(mContext, mExecutor, latch::countDown);
            boolean ok = latch.await(5, TimeUnit.SECONDS);
            if (!ok || !mService.isConnected()) {
                mLastError = "OMAPI SEService 连接超时或不可用";
                return false;
            }
            return true;
        } catch (Throwable t) {
            mLastError = "OMAPI 初始化失败: " + t.getMessage();
            return false;
        }
    }

    public synchronized List<SlotInfo> discoverReaders(boolean autoSelectBest) {
        List<SlotInfo> out = new ArrayList<>();
        UsbManager usbMgr = (UsbManager) mContext.getSystemService(Context.USB_SERVICE);

        // 1. External USB CCID Readers (Priority #1)
        List<UsbCcidTransport.UsbReaderDevice> usbList = UsbCcidTransport.findCcidDevices(mContext);
        for (UsbCcidTransport.UsbReaderDevice u : usbList) {
            boolean hasPerm = (usbMgr != null && usbMgr.hasPermission(u.device));
            if (!hasPerm) {
                out.add(new SlotInfo(
                        u.deviceKey, "USB", u.displayName,
                        "USB CCID · 点击授权访问（免 ARA-M）",
                        true, true, ReaderState.USB_NEED_PERMISSION, "", u
                ));
            } else {
                int presence = UsbCcidTransport.probeCardPresence(mContext, u);
                if (presence == 1) {
                    out.add(new SlotInfo(
                            u.deviceKey, "USB", u.displayName,
                            "USB CCID · 读卡器内未检测到卡片",
                            true, false, ReaderState.NO_CARD, "", u
                    ));
                } else {
                    out.add(new SlotInfo(
                            u.deviceKey, "USB", u.displayName,
                            "USB CCID · 已插卡（免 ARA-M 规则）",
                            true, true, ReaderState.READY_EUICC, "", u
                    ));
                }
            }
        }

        // 2. Built-in OMAPI SIM slots (skip NFC eSE* / SD*)
        if (ensureConnected()) {
            try {
                Reader[] readers = mService.getReaders();
                if (readers != null) {
                    for (Reader r : readers) {
                        String rName = r.getName();
                        if (rName == null) continue;
                        String upper = rName.toUpperCase(Locale.US);
                        if (!upper.startsWith("SIM") && !upper.startsWith("UICC")) {
                            continue;
                        }
                        boolean present = safePresent(r);
                        if (!present) {
                            out.add(new SlotInfo(
                                    rName, rName, "内置卡槽 " + rName, "OMAPI · 未插卡",
                                    false, false, ReaderState.NO_CARD, "", null
                            ));
                            continue;
                        }

                        ReaderState state;
                        String subtitle;
                        String atrHex = "";
                        Session s = null;
                        Channel ch = null;
                        try {
                            s = r.openSession();
                            byte[] atr = s.getATR();
                            if (atr != null && atr.length > 0) {
                                atrHex = toHex(atr);
                            }
                            String atrHint = atrHex.length() >= 8
                                    ? ("ATR " + atrHex.substring(0, 8) + "…") : "OMAPI";
                            ch = s.openLogicalChannel(ISDR_AID, (byte) 0x00);
                            if (ch != null) {
                                state = ReaderState.READY_EUICC;
                                subtitle = atrHint + " · eUICC/eSTK 就绪";
                            } else {
                                state = ReaderState.LOCKED_OR_REGULAR;
                                subtitle = "普通 SIM 卡或缺少 ARA-M 规则";
                            }
                        } catch (NoSuchElementException nse) {
                            state = ReaderState.NON_EUICC_SIM;
                            subtitle = "普通实体 SIM 卡（非 eUICC）";
                        } catch (SecurityException se) {
                            state = ReaderState.LOCKED_OR_REGULAR;
                            subtitle = "普通 SIM 卡，或 eSTK 尚未写入 ARA-M";
                        } catch (Throwable t) {
                            state = ReaderState.LOCKED_OR_REGULAR;
                            subtitle = "探测异常: " + t.getClass().getSimpleName();
                        } finally {
                            try { if (ch != null && ch.isOpen()) ch.close(); } catch (Throwable ignored) {}
                            try { if (s != null && !s.isClosed()) s.close(); } catch (Throwable ignored) {}
                        }

                        out.add(new SlotInfo(
                                rName, rName, "内置卡槽 " + rName, subtitle,
                                false, true, state, atrHex, null
                        ));
                    }
                }
            } catch (Throwable t) {
                Log.w(TAG, "discoverReaders OMAPI error", t);
            }
        }

        SlotInfo existing = null;
        for (SlotInfo s : out) {
            if (s.id.equalsIgnoreCase(mSelectedReaderId)) {
                existing = s;
                break;
            }
        }

        if (autoSelectBest || existing == null || existing.state == ReaderState.NO_CARD) {
            SlotInfo best = pickBestSlot(out, existing);
            if (best != null) {
                selectSlot(best);
            }
        } else {
            selectSlot(existing);
        }

        return out;
    }

    private SlotInfo pickBestSlot(List<SlotInfo> list, SlotInfo fallbackExisting) {
        for (SlotInfo s : list) {
            if (s.isUsb && s.state == ReaderState.READY_EUICC) return s;
        }
        for (SlotInfo s : list) {
            if (!s.isUsb && s.state == ReaderState.READY_EUICC && "SIM2".equalsIgnoreCase(s.name)) return s;
        }
        for (SlotInfo s : list) {
            if (!s.isUsb && s.state == ReaderState.READY_EUICC) return s;
        }
        for (SlotInfo s : list) {
            if (s.isUsb && s.state == ReaderState.USB_NEED_PERMISSION) return s;
        }
        if (fallbackExisting != null) return fallbackExisting;
        for (SlotInfo s : list) {
            if (s.present) return s;
        }
        return list.isEmpty() ? null : list.get(0);
    }

    /* ========================================================================
     * Multi-AID Card Handle API for Dart UsimReader (Option 1B OMAPI + USB)
     * ======================================================================== */

    public synchronized int openCardHandle(String readerId) {
        String clean = normalizeReaderId(readerId != null ? readerId : mSelectedReaderId);
        if (clean.startsWith("USB:")) {
            UsbCcidTransport.UsbReaderDevice dev = findUsbDeviceById(clean);
            if (dev == null) {
                mLastError = "未找到 USB 读卡器: " + clean;
                return -1;
            }
            UsbCcidTransport usb = new UsbCcidTransport(mContext);
            if (!usb.connect(dev)) {
                mLastError = usb.getLastError();
                return -1;
            }
            int hid = mHandleSeq.getAndIncrement();
            mCardHandles.put(hid, new CardHandle(hid, clean, true, null, usb, usb.getLastAtrHex()));
            return hid;
        }

        if (!ensureConnected()) return -1;
        Reader target = findOmapiReaderByName(clean);
        if (target == null) {
            mLastError = "未找到内置卡槽: " + clean;
            return -1;
        }
        if (!safePresent(target)) {
            mLastError = clean + " 卡槽未检测到卡片";
            return -1;
        }
        try {
            Session session = target.openSession();
            byte[] atr = session.getATR();
            String atrHex = (atr != null && atr.length > 0) ? toHex(atr) : "";
            int hid = mHandleSeq.getAndIncrement();
            mCardHandles.put(hid, new CardHandle(hid, clean, false, session, null, atrHex));
            return hid;
        } catch (SecurityException se) {
            throw new OmapiSecurityDeniedException(
                    "OMAPI 打开卡槽 " + clean + " 被拒绝（缺少 ARA-M 规则）: " + se.getMessage(), se);
        } catch (Throwable t) {
            mLastError = "打开 OMAPI 会话失败: " + t.getMessage();
            return -1;
        }
    }

    public synchronized void closeCardHandle(int handleId) {
        CardHandle h = mCardHandles.remove(handleId);
        if (h == null) return;
        if (h.isUsb) {
            if (h.usbTransport != null) {
                h.usbTransport.disconnect();
            }
            return;
        }
        for (Channel ch : h.omapiChannels.values()) {
            try { if (ch != null && ch.isOpen()) ch.close(); } catch (Throwable ignored) {}
        }
        h.omapiChannels.clear();
        if (h.omapiSession != null) {
            try { if (!h.omapiSession.isClosed()) h.omapiSession.close(); } catch (Throwable ignored) {}
        }
    }

    public synchronized String getCardHandleAtr(int handleId) {
        CardHandle h = mCardHandles.get(handleId);
        return h != null ? h.atrHex : "";
    }

    /**
     * Opens a logical channel for ANY AID (e.g. USIM A0000000871002 or ISD-R).
     * Returns logical channel id (>= 1), -1 if AID not found, or throws
     * [OmapiSecurityDeniedException] with code OMAPI_SECURITY_DENIED on SecurityException.
     */
    public synchronized int openCardLogicalChannel(int handleId, byte[] aid) {
        CardHandle h = mCardHandles.get(handleId);
        if (h == null || aid == null || aid.length == 0) return -1;

        if (h.isUsb) {
            int rc = h.usbTransport.openLogicalChannel(aid);
            if (rc < 0) {
                mLastError = h.usbTransport.getLastError();
                return -1;
            }
            return 1;
        }

        if (h.omapiSession == null || h.omapiSession.isClosed()) {
            mLastError = "OMAPI 会话已关闭";
            return -1;
        }
        Channel ch = null;
        try {
            ch = h.omapiSession.openLogicalChannel(aid, (byte) 0x00);
            if (ch == null) {
                return -1;
            }
            int assigned = h.nextChannelId.getAndIncrement();
            if (assigned > 19) assigned = 1;
            h.omapiChannels.put(assigned, ch);
            return assigned;
        } catch (SecurityException se) {
            try { if (ch != null && ch.isOpen()) ch.close(); } catch (Throwable ignored) {}
            throw new OmapiSecurityDeniedException(
                    "OMAPI 打开逻辑通道被系统拒绝（普通 SIM 卡或 eSTK 缺少 USIM ARA-M 规则）", se);
        } catch (NoSuchElementException nse) {
            try { if (ch != null && ch.isOpen()) ch.close(); } catch (Throwable ignored) {}
            return -1;
        } catch (Throwable t) {
            try { if (ch != null && ch.isOpen()) ch.close(); } catch (Throwable ignored) {}
            mLastError = "OMAPI 打开逻辑通道异常: " + t.getMessage();
            return -1;
        }
    }

    public synchronized void closeCardLogicalChannel(int handleId, int channelId) {
        CardHandle h = mCardHandles.get(handleId);
        if (h == null) return;
        if (h.isUsb) {
            h.usbTransport.closeLogicalChannel();
            return;
        }
        Channel ch = h.omapiChannels.remove(channelId);
        if (ch != null) {
            try { if (ch.isOpen()) ch.close(); } catch (Throwable ignored) {}
        }
    }

    public synchronized byte[] transmitCardHandle(int handleId, int channelId, byte[] apdu) {
        CardHandle h = mCardHandles.get(handleId);
        if (h == null || apdu == null || apdu.length < 4) return null;

        if (h.isUsb) {
            byte[] res = h.usbTransport.transmitForLpac(apdu);
            if (res == null) mLastError = h.usbTransport.getLastError();
            return res;
        }

        Channel ch = h.omapiChannels.get(channelId);
        if (ch == null || !ch.isOpen()) {
            // Fallback to sole open channel if caller passed channel 0
            if (h.omapiChannels.size() == 1) {
                ch = h.omapiChannels.values().iterator().next();
            }
        }
        if (ch == null || !ch.isOpen()) {
            mLastError = "OMAPI 逻辑通道未打开 (ch=" + channelId + ")";
            return null;
        }
        try {
            return ch.transmit(apdu);
        } catch (SecurityException se) {
            throw new OmapiSecurityDeniedException(
                    "OMAPI APDU 传输被拒绝: " + se.getMessage(), se);
        } catch (Throwable t) {
            mLastError = "OMAPI APDU 传输异常: " + t.getMessage();
            return null;
        }
    }

    public synchronized int resetReader(String readerId) {
        // Close any active card handles on this reader first
        String clean = normalizeReaderId(readerId != null ? readerId : mSelectedReaderId);
        List<Integer> toClose = new ArrayList<>();
        for (Map.Entry<Integer, CardHandle> e : mCardHandles.entrySet()) {
            if (e.getValue().readerId.equalsIgnoreCase(clean)) {
                toClose.add(e.getKey());
            }
        }
        for (Integer id : toClose) {
            closeCardHandle(id);
        }
        selectReaderById(clean);
        forceResetSessions();
        return 0;
    }

    private Reader findOmapiReaderByName(String name) {
        if (!ensureConnected()) return null;
        Reader[] readers = mService.getReaders();
        if (readers == null) return null;
        for (Reader r : readers) {
            if (r.getName() != null && r.getName().equalsIgnoreCase(name)) {
                return r;
            }
        }
        return null;
    }

    /* ========================================================================
     * LpacBridge Implementation (USB CCID + Built-in OMAPI ISD-R)
     * ======================================================================== */

    private Reader findTargetOmapiReader() {
        if (!ensureConnected()) return null;
        Reader[] readers = mService.getReaders();
        if (readers == null || readers.length == 0) {
            mLastError = "未发现任何 OMAPI 读卡器";
            return null;
        }
        for (Reader r : readers) {
            if (r.getName().equalsIgnoreCase(mSelectedReaderId)) {
                return r;
            }
        }
        for (String pref : new String[] { "SIM2", "SIM1" }) {
            for (Reader r : readers) {
                if (r.getName().equalsIgnoreCase(pref) && safePresent(r)) {
                    mSelectedReaderId = r.getName();
                    mSelectedShortLabel = r.getName();
                    mSelectedDisplayName = "内置卡槽 " + r.getName();
                    mSelectedIsUsb = false;
                    return r;
                }
            }
        }
        mLastError = "未找到可用的内置 SIM 卡槽";
        return null;
    }

    private static boolean safePresent(Reader r) {
        try {
            return r.isSecureElementPresent();
        } catch (Throwable ignored) {
            return false;
        }
    }

    public synchronized void forceResetSessions() {
        if (mSelectedIsUsb) {
            mUsbTransport.disconnect();
            try { Thread.sleep(250); } catch (InterruptedException ignored) { Thread.currentThread().interrupt(); }
            return;
        }
        closeChannelQuietly();
        closeSessionQuietly();
        if (mService != null && mService.isConnected()) {
            try {
                Reader[] readers = mService.getReaders();
                if (readers != null) {
                    for (Reader r : readers) {
                        if (r.getName().equalsIgnoreCase(mSelectedReaderId)) {
                            r.closeSessions();
                        }
                    }
                }
            } catch (Throwable t) {
                Log.w(TAG, "closeSessions warning", t);
            }
        }
        try { Thread.sleep(350); } catch (InterruptedException ignored) { Thread.currentThread().interrupt(); }
    }

    public synchronized void shutdown() {
        for (Integer id : new ArrayList<>(mCardHandles.keySet())) {
            closeCardHandle(id);
        }
        mUsbTransport.disconnect();
        closeChannelQuietly();
        closeSessionQuietly();
        if (mService != null) {
            try {
                if (mService.isConnected()) mService.shutdown();
            } catch (Throwable ignored) {}
            mService = null;
        }
    }

    private void closeChannelQuietly() {
        if (mChannel != null) {
            try { if (mChannel.isOpen()) mChannel.close(); } catch (Throwable ignored) {}
            mChannel = null;
        }
    }

    private void closeSessionQuietly() {
        if (mSession != null) {
            try { if (!mSession.isClosed()) mSession.close(); } catch (Throwable ignored) {}
            mSession = null;
        }
    }

    @Override
    public synchronized int apduConnect() {
        mLastError = "";
        if (mSelectedIsUsb) {
            UsbCcidTransport.UsbReaderDevice target = mSelectedUsbDevice;
            if (target == null) {
                target = findUsbDeviceById(mSelectedReaderId);
                mSelectedUsbDevice = target;
            }
            if (target == null) {
                mLastError = "USB 读卡器已断开连接";
                return -1;
            }
            boolean ok = mUsbTransport.connect(target);
            if (!ok) {
                mLastError = mUsbTransport.getLastError();
                return -1;
            }
            mLastAtrHex = mUsbTransport.getLastAtrHex();
            return 0;
        }

        closeChannelQuietly();
        closeSessionQuietly();
        Reader reader = findTargetOmapiReader();
        if (reader == null) return -1;
        if (!safePresent(reader)) {
            mLastError = reader.getName() + " 卡槽未检测到卡片";
            return -1;
        }
        try {
            mSession = reader.openSession();
            byte[] atr = mSession.getATR();
            mLastAtrHex = (atr != null && atr.length > 0) ? toHex(atr) : "";
            return 0;
        } catch (Throwable t) {
            mLastError = "打开 OMAPI 会话失败 (" + reader.getName() + "): " + t.getMessage();
            closeSessionQuietly();
            return -1;
        }
    }

    @Override
    public synchronized void apduDisconnect() {
        if (mSelectedIsUsb) {
            mUsbTransport.disconnect();
            return;
        }
        closeChannelQuietly();
        closeSessionQuietly();
    }

    @Override
    public synchronized int apduLogicChannelOpen(byte[] aid) {
        if (mSelectedIsUsb) {
            int ch = mUsbTransport.openLogicalChannel(aid);
            if (ch < 0) mLastError = mUsbTransport.getLastError();
            return ch;
        }
        if (mSession == null || mSession.isClosed()) {
            mLastError = "OMAPI 会话未打开";
            return -1;
        }
        closeChannelQuietly();
        try {
            mChannel = mSession.openLogicalChannel(aid, (byte) 0x00);
            if (mChannel == null) {
                mLastError = mSelectedShortLabel + " 无法打开 ISD-R 通道";
                return -1;
            }
            return 0;
        } catch (SecurityException se) {
            mLastError = ERR_OMAPI_SECURITY_DENIED + ": " + mSelectedShortLabel + " 访问被系统拦截";
            return -1;
        } catch (NoSuchElementException nse) {
            mLastError = mSelectedShortLabel + " 是普通实体 SIM 卡（未找到 ISD-R 应用）";
            return -1;
        } catch (Throwable t) {
            mLastError = "打开逻辑通道失败 (" + mSelectedShortLabel + "): " + t.getMessage();
            return -1;
        }
    }

    @Override
    public synchronized void apduLogicChannelClose(int channel) {
        if (mSelectedIsUsb) {
            mUsbTransport.closeLogicalChannel();
            return;
        }
        closeChannelQuietly();
    }

    @Override
    public synchronized byte[] apduTransmit(byte[] tx) {
        if (mSelectedIsUsb) {
            byte[] res = mUsbTransport.transmitForLpac(tx);
            if (res == null) mLastError = mUsbTransport.getLastError();
            return res;
        }
        if (mChannel == null || !mChannel.isOpen()) {
            mLastError = "逻辑通道已关闭";
            return null;
        }
        for (int attempt = 0; attempt < 2; attempt++) {
            try {
                return mChannel.transmit(tx);
            } catch (Throwable t) {
                mLastError = "APDU 传输失败: " + t.getMessage();
                if (attempt == 0) {
                    try { Thread.sleep(150); } catch (InterruptedException ignored) {
                        Thread.currentThread().interrupt();
                        break;
                    }
                }
            }
        }
        return null;
    }

    private synchronized SSLSocketFactory getGsmaSslSocketFactory() {
        if (mGsmaSslFactory != null) return mGsmaSslFactory;
        try {
            TrustManagerFactory sysTmf = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm());
            sysTmf.init((KeyStore) null);
            X509TrustManager sysTm = findX509Tm(sysTmf.getTrustManagers());

            KeyStore gsmaKs = KeyStore.getInstance(KeyStore.getDefaultType());
            gsmaKs.load(null, null);
            try (InputStream pemIn = mContext.getAssets().open("rsp_ci/gsma_rsp_ci_roots.pem")) {
                CertificateFactory cf = CertificateFactory.getInstance("X.509");
                Collection<? extends Certificate> certs = cf.generateCertificates(pemIn);
                int idx = 0;
                for (Certificate c : certs) {
                    gsmaKs.setCertificateEntry("gsma_ci_" + (idx++), c);
                }
            } catch (Throwable ignored) {
                return null;
            }
            TrustManagerFactory gsmaTmf = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm());
            gsmaTmf.init(gsmaKs);
            X509TrustManager gsmaTm = findX509Tm(gsmaTmf.getTrustManagers());

            final X509TrustManager fSys = sysTm;
            final X509TrustManager fGsma = gsmaTm;
            X509TrustManager composite = new X509TrustManager() {
                @Override
                public void checkClientTrusted(X509Certificate[] chain, String authType) throws CertificateException {
                    if (fSys != null) fSys.checkClientTrusted(chain, authType);
                }

                @Override
                public void checkServerTrusted(X509Certificate[] chain, String authType) throws CertificateException {
                    CertificateException lastErr = null;
                    if (fGsma != null) {
                        try { fGsma.checkServerTrusted(chain, authType); return; }
                        catch (CertificateException ce) { lastErr = ce; }
                    }
                    if (fSys != null) { fSys.checkServerTrusted(chain, authType); return; }
                    if (lastErr != null) throw lastErr;
                }

                @Override
                public X509Certificate[] getAcceptedIssuers() {
                    List<X509Certificate> all = new ArrayList<>();
                    if (fGsma != null && fGsma.getAcceptedIssuers() != null) {
                        for (X509Certificate c : fGsma.getAcceptedIssuers()) all.add(c);
                    }
                    if (fSys != null && fSys.getAcceptedIssuers() != null) {
                        for (X509Certificate c : fSys.getAcceptedIssuers()) all.add(c);
                    }
                    return all.toArray(new X509Certificate[0]);
                }
            };

            SSLContext sc = SSLContext.getInstance("TLS");
            sc.init(null, new TrustManager[] { composite }, null);
            mGsmaSslFactory = sc.getSocketFactory();
            return mGsmaSslFactory;
        } catch (Throwable t) {
            Log.w(TAG, "Failed to init GSMA RSP CI SSLSocketFactory", t);
            return null;
        }
    }

    private static X509TrustManager findX509Tm(TrustManager[] tms) {
        if (tms == null) return null;
        for (TrustManager tm : tms) {
            if (tm instanceof X509TrustManager) return (X509TrustManager) tm;
        }
        return null;
    }

    @Override
    public int httpTransmit(String urlStr, byte[] tx, String[] headers, byte[][] outRx) {
        mLastError = "";
        mLastHttpCode = 0;
        mLastHttpErrorKind = "";
        mLastHttpUrl = urlStr != null ? urlStr : "";
        HttpURLConnection conn = null;
        try {
            URL url = new URL(urlStr);
            conn = (HttpURLConnection) url.openConnection();
            if (conn instanceof HttpsURLConnection) {
                SSLSocketFactory sf = getGsmaSslSocketFactory();
                if (sf != null) {
                    ((HttpsURLConnection) conn).setSSLSocketFactory(sf);
                }
            }
            conn.setRequestMethod("POST");
            conn.setConnectTimeout(25000);
            conn.setReadTimeout(35000);
            conn.setUseCaches(false);
            conn.setDoInput(true);
            conn.setDoOutput(true);
            conn.setRequestProperty("Connection", "close");
            if (headers != null) {
                for (String h : headers) {
                    if (h == null) continue;
                    int idx = h.indexOf(':');
                    if (idx > 0) {
                        conn.setRequestProperty(h.substring(0, idx).trim(), h.substring(idx + 1).trim());
                    }
                }
            }
            if (tx != null && tx.length > 0) {
                conn.setFixedLengthStreamingMode(tx.length);
                try (OutputStream os = conn.getOutputStream()) {
                    os.write(tx);
                    os.flush();
                }
            } else {
                conn.setFixedLengthStreamingMode(0);
            }

            int code = conn.getResponseCode();
            mLastHttpCode = code;
            InputStream is = (code >= 200 && code < 400) ? conn.getInputStream() : conn.getErrorStream();
            if (is != null) {
                try (InputStream in = is; ByteArrayOutputStream baos = new ByteArrayOutputStream()) {
                    byte[] buf = new byte[4096];
                    int n;
                    while ((n = in.read(buf)) != -1) baos.write(buf, 0, n);
                    outRx[0] = baos.toByteArray();
                }
            } else {
                outRx[0] = new byte[0];
            }
            if (code >= 400) {
                mLastHttpErrorKind = "HTTP";
                mLastError = "[HTTP " + code + "] SM-DP+ 返回错误";
            }
            return code;
        } catch (Throwable t) {
            mLastHttpErrorKind = "NET";
            mLastError = "[网络请求失败] " + t.getClass().getSimpleName() + ": " + t.getMessage();
            return -1;
        } finally {
            if (conn != null) conn.disconnect();
        }
    }

    public static String toHex(byte[] data) {
        if (data == null) return "";
        StringBuilder sb = new StringBuilder(data.length * 2);
        for (byte b : data) {
            sb.append(String.format(Locale.US, "%02X", b & 0xFF));
        }
        return sb.toString();
    }

    public static byte[] fromHex(String hex) {
        if (hex == null) return new byte[0];
        String clean = hex.replaceAll("[^0-9a-fA-F]", "");
        int n = clean.length() / 2;
        byte[] out = new byte[n];
        for (int i = 0; i < n; i++) {
            out[i] = (byte) Integer.parseInt(clean.substring(i * 2, i * 2 + 2), 16);
        }
        return out;
    }
}
