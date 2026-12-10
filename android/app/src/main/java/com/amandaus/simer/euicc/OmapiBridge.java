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
import java.util.NoSuchElementException;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executor;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;

import javax.net.ssl.HttpsURLConnection;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLSocketFactory;
import javax.net.ssl.TrustManager;
import javax.net.ssl.TrustManagerFactory;
import javax.net.ssl.X509TrustManager;

/**
 * Unified LpacBridge supporting BOTH:
 *  1) External USB CCID Smartcard Readers (Generic EMV / Alcor / ACS / ESTK USB — zero ARA-M needed)
 *  2) Built-in OMAPI SIM slots (SIM1 / SIM2 — automatically filters out NFC eSE* secure elements
 *     and probes each slot's real ISD-R / ARA-M status so regular SIM cards are never mislabeled).
 */
public final class OmapiBridge implements LpacBridge {
    private static final String TAG = "SimerCardBridge";

    public static final byte[] ISDR_AID = new byte[] {
            (byte) 0xA0, 0x00, 0x00, 0x05, 0x59, 0x10, 0x10, (byte) 0xFF,
            (byte) 0xFF, (byte) 0xFF, (byte) 0xFF, (byte) 0x89, 0x00, 0x00, 0x01, 0x00
    };

    public enum ReaderState {
        READY_EUICC,          // Verified eUICC / ISD-R ready (or USB reader with card inserted)
        USB_NEED_PERMISSION,  // USB CCID reader detected, needs Android USB permission
        NO_CARD,              // Empty slot or USB reader with no card inserted
        NON_EUICC_SIM,        // Regular physical SIM (no ISD-R)
        LOCKED_OR_REGULAR     // OMAPI SecurityException (either regular SIM without ARA-M or eSTK missing SHA-1 rule)
    }

    public static final class SlotInfo {
        public final String id;            // "USB:/dev/bus/usb/..." or "SIM2" / "SIM1"
        public final String name;          // Short chip label, e.g. "USB" or "SIM2"
        public final String displayName;   // Full title, e.g. "Generic EMV Smartcard Reader" or "内置卡槽 SIM2"
        public final String subtitle;      // Concise status description
        public final boolean isUsb;
        public final boolean present;
        public final ReaderState state;
        public final UsbCcidTransport.UsbReaderDevice usbDevice;

        public SlotInfo(String id, String name, String displayName, String subtitle,
                        boolean isUsb, boolean present, ReaderState state,
                        UsbCcidTransport.UsbReaderDevice usbDevice) {
            this.id = id;
            this.name = name;
            this.displayName = displayName;
            this.subtitle = subtitle;
            this.isUsb = isUsb;
            this.present = present;
            this.state = state;
            this.usbDevice = usbDevice;
        }
    }

    private final Context mContext;
    private final Executor mExecutor = Executors.newSingleThreadExecutor();
    private final UsbCcidTransport mUsbTransport;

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

    public void setSelectedReaderName(String readerName) {
        if (readerName != null && !readerName.isEmpty()) {
            this.mSelectedReaderId = readerName;
            this.mSelectedShortLabel = readerName;
            this.mSelectedDisplayName = readerName.startsWith("USB:") ? "USB 读卡器" : ("内置卡槽 " + readerName);
            this.mSelectedIsUsb = readerName.startsWith("USB:");
        }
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

    /**
     * Discovers all external USB CCID readers + built-in OMAPI SIM slots (skipping NFC eSE/SD).
     * Automatically selects the best ready eUICC reader if current selection is empty or disconnected.
     */
    public synchronized List<SlotInfo> discoverReaders(boolean autoSelectBest) {
        List<SlotInfo> out = new ArrayList<>();
        UsbManager usbMgr = (UsbManager) mContext.getSystemService(Context.USB_SERVICE);

        // 1. External USB CCID Readers (Priority #1)
        List<UsbCcidTransport.UsbReaderDevice> usbList = UsbCcidTransport.findCcidDevices(mContext);
        for (UsbCcidTransport.UsbReaderDevice u : usbList) {
            boolean hasPerm = (usbMgr != null && usbMgr.hasPermission(u.device));
            if (!hasPerm) {
                out.add(new SlotInfo(
                        u.deviceKey,
                        "USB",
                        u.displayName,
                        "USB CCID · 点击授权访问（免 ARA-M）",
                        true,
                        true,
                        ReaderState.USB_NEED_PERMISSION,
                        u
                ));
            } else {
                int presence = UsbCcidTransport.probeCardPresence(mContext, u);
                if (presence == 1) {
                    out.add(new SlotInfo(
                            u.deviceKey,
                            "USB",
                            u.displayName,
                            "USB CCID · 读卡器内未检测到卡片",
                            true,
                            false,
                            ReaderState.NO_CARD,
                            u
                    ));
                } else {
                    out.add(new SlotInfo(
                            u.deviceKey,
                            "USB",
                            u.displayName,
                            "USB CCID · 已插卡（免 ARA-M 规则）",
                            true,
                            true,
                            ReaderState.READY_EUICC,
                            u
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
                            // Skip eSE1 (NFC Secure Element) and SD readers
                            continue;
                        }
                        boolean present = safePresent(r);
                        if (!present) {
                            out.add(new SlotInfo(
                                    rName,
                                    rName,
                                    "内置卡槽 " + rName,
                                    "OMAPI · 未插卡",
                                    false,
                                    false,
                                    ReaderState.NO_CARD,
                                    null
                            ));
                            continue;
                        }
                        // Probe actual ISD-R capability so regular SIM cards aren't mislabeled
                        ReaderState state;
                        String subtitle;
                        Session s = null;
                        Channel ch = null;
                        try {
                            s = r.openSession();
                            byte[] atr = s.getATR();
                            String atrHint = (atr != null && atr.length >= 4)
                                    ? ("ATR " + toHex(atr).substring(0, Math.min(8, atr.length * 2)) + "…")
                                    : "OMAPI";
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
                                rName,
                                rName,
                                "内置卡槽 " + rName,
                                subtitle,
                                false,
                                true,
                                state,
                                null
                        ));
                    }
                }
            } catch (Throwable t) {
                Log.w(TAG, "discoverReaders OMAPI error", t);
            }
        }

        // Keep existing selection synced if still present & usable; otherwise auto-select best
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
        // 1. USB CCID reader with card inserted & permission granted
        for (SlotInfo s : list) {
            if (s.isUsb && s.state == ReaderState.READY_EUICC) return s;
        }
        // 2. Built-in OMAPI SIM slot verified as READY_EUICC (prefer SIM2 over SIM1 if both ready)
        for (SlotInfo s : list) {
            if (!s.isUsb && s.state == ReaderState.READY_EUICC && "SIM2".equalsIgnoreCase(s.name)) return s;
        }
        for (SlotInfo s : list) {
            if (!s.isUsb && s.state == ReaderState.READY_EUICC) return s;
        }
        // 3. USB CCID reader awaiting permission
        for (SlotInfo s : list) {
            if (s.isUsb && s.state == ReaderState.USB_NEED_PERMISSION) return s;
        }
        // 4. Existing selection if still present
        if (fallbackExisting != null) return fallbackExisting;
        // 5. First present SIM
        for (SlotInfo s : list) {
            if (s.present) return s;
        }
        return list.isEmpty() ? null : list.get(0);
    }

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
        try {
            Thread.sleep(350);
        } catch (InterruptedException ignored) {
            Thread.currentThread().interrupt();
        }
    }

    public synchronized void shutdown() {
        mUsbTransport.disconnect();
        closeChannelQuietly();
        closeSessionQuietly();
        if (mService != null) {
            try {
                if (mService.isConnected()) {
                    mService.shutdown();
                }
            } catch (Throwable ignored) {}
            mService = null;
        }
    }

    private void closeChannelQuietly() {
        if (mChannel != null) {
            try {
                if (mChannel.isOpen()) mChannel.close();
            } catch (Throwable ignored) {}
            mChannel = null;
        }
    }

    private void closeSessionQuietly() {
        if (mSession != null) {
            try {
                if (!mSession.isClosed()) mSession.close();
            } catch (Throwable ignored) {}
            mSession = null;
        }
    }

    @Override
    public synchronized int apduConnect() {
        mLastError = "";
        if (mSelectedIsUsb) {
            // Re-resolve USB device if handle was refreshed
            UsbCcidTransport.UsbReaderDevice target = mSelectedUsbDevice;
            if (target == null) {
                for (UsbCcidTransport.UsbReaderDevice u : UsbCcidTransport.findCcidDevices(mContext)) {
                    if (u.deviceKey.equalsIgnoreCase(mSelectedReaderId)) {
                        target = u;
                        mSelectedUsbDevice = u;
                        break;
                    }
                }
            }
            if (target == null) {
                mLastError = "USB 读卡器已断开连接，请检查转接头或切换回内置卡槽";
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
            if (ch < 0) {
                mLastError = mUsbTransport.getLastError();
            }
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
                mLastError = mSelectedShortLabel + " 无法打开 ISD-R 通道（该卡槽可能是普通 SIM 卡，或 eSTK 未写入本应用 ARA-M 规则）";
                return -1;
            }
            return 0;
        } catch (SecurityException se) {
            mLastError = mSelectedShortLabel + " 访问被系统拦截：如果此卡槽插的是普通手机卡（非 eSTK），请点击顶部切换至 eSTK 所在卡槽或 USB 读卡器；如果确认是 eSTK，请在「诊断」页复制 SHA-1 写入第 4 槽 ARA-M。";
            return -1;
        } catch (NoSuchElementException nse) {
            mLastError = mSelectedShortLabel + " 是普通实体 SIM 卡（未找到 ISD-R 应用），请点击顶部切换至 eSTK 所在卡槽或 USB 读卡器。";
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
            if (res == null) {
                mLastError = mUsbTransport.getLastError();
            }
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
            // 1. Default Android system TrustManager (WebPKI roots)
            TrustManagerFactory sysTmf = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm());
            sysTmf.init((KeyStore) null);
            X509TrustManager sysTm = findX509Tm(sysTmf.getTrustManagers());

            // 2. GSMA SGP.22 RSP CI Root Certificates bundled in assets/rsp_ci/gsma_rsp_ci_roots.pem
            KeyStore gsmaKs = KeyStore.getInstance(KeyStore.getDefaultType());
            gsmaKs.load(null, null);
            try (InputStream pemIn = mContext.getAssets().open("rsp_ci/gsma_rsp_ci_roots.pem")) {
                CertificateFactory cf = CertificateFactory.getInstance("X.509");
                Collection<? extends Certificate> certs = cf.generateCertificates(pemIn);
                int idx = 0;
                for (Certificate c : certs) {
                    gsmaKs.setCertificateEntry("gsma_ci_" + (idx++), c);
                }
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
                        try {
                            fGsma.checkServerTrusted(chain, authType);
                            return;
                        } catch (CertificateException ce) {
                            lastErr = ce;
                        }
                    }
                    if (fSys != null) {
                        fSys.checkServerTrusted(chain, authType);
                        return;
                    }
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
                        String key = h.substring(0, idx).trim();
                        String val = h.substring(idx + 1).trim();
                        conn.setRequestProperty(key, val);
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
                    while ((n = in.read(buf)) != -1) {
                        baos.write(buf, 0, n);
                    }
                    outRx[0] = baos.toByteArray();
                }
            } else {
                outRx[0] = new byte[0];
            }
            if (code >= 400) {
                mLastHttpErrorKind = "HTTP";
                String body = (outRx[0] != null && outRx[0].length > 0)
                        ? new String(outRx[0], java.nio.charset.StandardCharsets.UTF_8) : "";
                if (body.length() > 180) body = body.substring(0, 180) + "…";
                mLastError = "[HTTP " + code + "] SM-DP+ 返回错误" + (body.isEmpty() ? "" : (": " + body));
            }
            return code;
        } catch (java.net.UnknownHostException uhe) {
            mLastHttpErrorKind = "DNS";
            String host = "";
            try { host = new URL(urlStr).getHost(); } catch (Throwable ignored) {}
            mLastError = "[DNS 无法解析] 域名 \"" + host + "\" 无可用解析记录（可能是运营商/Thales 停用地址或仅限本国网络，如确认无需回执可直接本地删除释放空间）。\n原始错误: " + uhe.getMessage();
            return -1;
        } catch (javax.net.ssl.SSLException ssle) {
            mLastHttpErrorKind = "TLS";
            mLastError = "[TLS 证书/握手失败] 已启用 9 个 GSMA RSP CI 根证书 + 系统 CA，仍无法建立安全连接。\n目标: " + urlStr + "\n原始错误: " + ssle.getClass().getSimpleName() + ": " + ssle.getMessage();
            return -1;
        } catch (java.net.SocketTimeoutException ste) {
            mLastHttpErrorKind = "TIMEOUT";
            mLastError = "[网络超时] 连接 SM-DP+ 超时，请检查代理或切换网络后重试。\n目标: " + urlStr + "\n原始错误: " + ste.getMessage();
            return -1;
        } catch (Throwable t) {
            mLastHttpErrorKind = "NET";
            mLastError = "[网络请求失败] 目标: " + urlStr + "\n" + t.getClass().getSimpleName() + ": " + t.getMessage();
            return -1;
        } finally {
            if (conn != null) conn.disconnect();
        }
    }

    public synchronized String runCompatibilityCheck() {
        StringBuilder sb = new StringBuilder();
        PackageManager pm = mContext.getPackageManager();
        boolean hasUicc = pm.hasSystemFeature(PackageManager.FEATURE_SE_OMAPI_UICC);
        boolean hasUsbHost = pm.hasSystemFeature(PackageManager.FEATURE_USB_HOST);
        sb.append("• USB Host 读卡器支持: ").append(hasUsbHost ? "支持 (CCID 免 ARA-M)" : "不支持").append("\n");
        sb.append("• OMAPI UICC 硬件特性: ").append(hasUicc ? "支持" : "未声明").append("\n");
        sb.append("• libsimer_lpac.so 引擎: ")
                .append(LpacEngine.isLoaded() ? "已加载 (arm64-v8a)" : "加载失败: " + LpacEngine.getLoadError())
                .append("\n");

        List<SlotInfo> slots = discoverReaders(false);
        if (slots.isEmpty()) {
            sb.append("\n未检测到任何 USB 读卡器或内置 SIM 卡槽。");
            return sb.toString();
        }
        for (SlotInfo s : slots) {
            sb.append("\n[").append(s.displayName).append("] ");
            switch (s.state) {
                case READY_EUICC:
                    sb.append("✓ 可用 — ").append(s.subtitle);
                    break;
                case USB_NEED_PERMISSION:
                    sb.append("⚠ 需授权 — ").append(s.subtitle);
                    break;
                case NO_CARD:
                    sb.append("○ 未插卡");
                    break;
                case NON_EUICC_SIM:
                    sb.append("— 普通实体 SIM 卡（非 eUICC）");
                    break;
                case LOCKED_OR_REGULAR:
                    sb.append("— ").append(s.subtitle);
                    break;
            }
        }
        return sb.toString();
    }

    public static String toHex(byte[] data) {
        if (data == null) return "";
        StringBuilder sb = new StringBuilder(data.length * 2);
        for (byte b : data) {
            sb.append(String.format(Locale.US, "%02X", b & 0xFF));
        }
        return sb.toString();
    }
}
