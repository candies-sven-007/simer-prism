package com.amandaus.simer.euicc;

import android.content.Context;
import android.hardware.usb.UsbConstants;
import android.hardware.usb.UsbDevice;
import android.hardware.usb.UsbDeviceConnection;
import android.hardware.usb.UsbEndpoint;
import android.hardware.usb.UsbInterface;
import android.hardware.usb.UsbManager;
import android.util.Log;

import java.io.ByteArrayOutputStream;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;

/**
 * Pure-Java USB CCID Rev 1.1 smartcard driver (Bulk-OUT / Bulk-IN) for external USB readers
 * such as Generic EMV Smartcard Reader (Alcor Micro AU9540/AU9560), ACS, Gemalto, and eSTK USB.
 *
 * Handles:
 *  - CCID class descriptor (0x21) dwFeatures detection (TPDU vs Short/Extended APDU)
 *  - PC_to_RDR_GetSlotStatus (0x65) for accurate card-presence detection
 *  - PC_to_RDR_IccPowerOn (0x62) with Auto -> 3.0V -> 1.8V -> 5.0V fallback + ATR parsing
 *  - PC_to_RDR_XfrBlock (0x6F) with WTX Time-Extension loop
 *  - ISO 7816-4 T=0 TPDU Case 1-4 handling, 61 xx GET RESPONSE chaining, and 6C xx Le retry
 *  - ISO 7816-4 MANAGE CHANNEL logical channel open/close + CLA channel bit encoding for lpac
 */
public final class UsbCcidTransport {
    private static final String TAG = "SimerUsbCcid";

    private static final byte MSG_SET_PARAMETERS  = 0x61;
    private static final byte MSG_ICC_POWER_ON    = 0x62;
    private static final byte MSG_ICC_POWER_OFF   = 0x63;
    private static final byte MSG_GET_SLOT_STATUS = 0x65;
    private static final byte MSG_XFR_BLOCK       = 0x6F;

    private static final int FEATURE_TPDU          = 0x00010000;
    private static final int FEATURE_SHORT_APDU    = 0x00020000;
    private static final int FEATURE_EXTENDED_APDU = 0x00040000;

    private static final int TIMEOUT_MS = 12000;

    public static final class UsbReaderDevice {
        public final UsbDevice device;
        public final UsbInterface ccidInterface;
        public final UsbEndpoint epOut;
        public final UsbEndpoint epIn;
        public final String displayName;
        public final String deviceKey;

        public UsbReaderDevice(UsbDevice device, UsbInterface iface, UsbEndpoint out, UsbEndpoint in, String displayName) {
            this.device = device;
            this.ccidInterface = iface;
            this.epOut = out;
            this.epIn = in;
            this.displayName = displayName;
            this.deviceKey = "USB:" + device.getDeviceName();
        }
    }

    private final Context mContext;
    private UsbReaderDevice mTarget;
    private UsbDeviceConnection mConn;
    private boolean mClaimed = false;
    private byte mSeq = 0;
    private int mExchangeLevel = FEATURE_TPDU;
    private boolean mProtocolT1 = false;
    private int mLogicalChannel = 0;
    private boolean mManagedChannel = false;
    private byte[] mLastAid = null;
    private boolean mInSoftReopen = false;
    private long mLastPowerOffMs = 0L;
    private volatile String mLastAtrHex = "";
    private volatile String mLastError = "";

    public UsbCcidTransport(Context context) {
        this.mContext = context.getApplicationContext();
    }

    public String getLastAtrHex() {
        return mLastAtrHex;
    }

    public String getLastError() {
        return mLastError;
    }

    public static List<UsbReaderDevice> findCcidDevices(Context ctx) {
        List<UsbReaderDevice> list = new ArrayList<>();
        if (ctx == null) return list;
        UsbManager mgr = (UsbManager) ctx.getSystemService(Context.USB_SERVICE);
        if (mgr == null) return list;
        HashMap<String, UsbDevice> map = mgr.getDeviceList();
        if (map == null || map.isEmpty()) return list;

        for (UsbDevice dev : map.values()) {
            UsbReaderDevice found = matchCcidDevice(dev);
            if (found != null) {
                list.add(found);
            }
        }
        return list;
    }

    public static UsbReaderDevice matchCcidDevice(UsbDevice dev) {
        if (dev == null) return null;
        int ifaceCount = dev.getInterfaceCount();
        for (int i = 0; i < ifaceCount; i++) {
            UsbInterface iface = dev.getInterface(i);
            if (iface == null) continue;
            if (iface.getInterfaceClass() == UsbConstants.USB_CLASS_CSCID) {
                UsbEndpoint epOut = null;
                UsbEndpoint epIn = null;
                for (int e = 0; e < iface.getEndpointCount(); e++) {
                    UsbEndpoint ep = iface.getEndpoint(e);
                    if (ep.getType() == UsbConstants.USB_ENDPOINT_XFER_BULK) {
                        if (ep.getDirection() == UsbConstants.USB_DIR_OUT && epOut == null) {
                            epOut = ep;
                        } else if (ep.getDirection() == UsbConstants.USB_DIR_IN && epIn == null) {
                            epIn = ep;
                        }
                    }
                }
                if (epOut != null && epIn != null) {
                    String prod = null;
                    try { prod = dev.getProductName(); } catch (Throwable ignored) {}
                    if (prod == null || prod.trim().isEmpty()) {
                        prod = String.format(Locale.US, "USB 读卡器 (%04X:%04X)", dev.getVendorId(), dev.getProductId());
                    } else {
                        prod = prod.trim();
                    }
                    return new UsbReaderDevice(dev, iface, epOut, epIn, prod);
                }
            }
        }
        return null;
    }

    /**
     * Quick non-destructive probe of an already-permitted USB CCID device:
     * returns 0 = card present, 1 = no card, -1 = error.
     */
    public static int probeCardPresence(Context ctx, UsbReaderDevice reader) {
        UsbManager mgr = (UsbManager) ctx.getSystemService(Context.USB_SERVICE);
        if (mgr == null || reader == null || !mgr.hasPermission(reader.device)) return -1;
        UsbDeviceConnection conn = null;
        boolean claimed = false;
        try {
            conn = mgr.openDevice(reader.device);
            if (conn == null) return -1;
            claimed = conn.claimInterface(reader.ccidInterface, true);
            if (!claimed) return -1;

            byte[] cmd = new byte[10];
            cmd[0] = MSG_GET_SLOT_STATUS;
            cmd[5] = 0; // slot 0
            cmd[6] = 1; // seq
            int w = conn.bulkTransfer(reader.epOut, cmd, cmd.length, 2500);
            if (w < 10) return -1;

            byte[] resp = new byte[Math.max(64, reader.epIn.getMaxPacketSize())];
            int r = conn.bulkTransfer(reader.epIn, resp, resp.length, 2500);
            if (r < 10) return -1;
            int iccStatus = resp[7] & 0x03;
            return (iccStatus == 2) ? 1 : 0;
        } catch (Throwable t) {
            Log.w(TAG, "probeCardPresence error", t);
            return -1;
        } finally {
            if (conn != null) {
                if (claimed) {
                    try { conn.releaseInterface(reader.ccidInterface); } catch (Throwable ignored) {}
                }
                try { conn.close(); } catch (Throwable ignored) {}
            }
        }
    }

    public synchronized boolean connect(UsbReaderDevice target) {
        disconnect();
        mLastError = "";
        mLastAtrHex = "";
        mTarget = target;
        if (target == null) {
            mLastError = "未找到 USB 读卡器";
            return false;
        }
        UsbManager mgr = (UsbManager) mContext.getSystemService(Context.USB_SERVICE);
        if (mgr == null) {
            mLastError = "系统不支持 USB Host 服务";
            return false;
        }
        if (!mgr.hasPermission(target.device)) {
            mLastError = "未获得 USB 读卡器访问权限，请在顶部读卡器菜单点击授权";
            return false;
        }
        try {
            // Enforce brief power-cycle settle gap for Generic EMV / Alcor CCID readers
            long sinceOff = System.currentTimeMillis() - mLastPowerOffMs;
            if (sinceOff >= 0 && sinceOff < 180L) {
                try { Thread.sleep(180L - sinceOff); } catch (InterruptedException ignored) { Thread.currentThread().interrupt(); }
            }

            mConn = mgr.openDevice(target.device);
            if (mConn == null) {
                mLastError = "无法打开 USB 读卡器设备，请重新插拔";
                return false;
            }
            mClaimed = mConn.claimInterface(target.ccidInterface, true);
            if (!mClaimed) {
                mLastError = "USB 读卡器接口正被占用，请稍后重试或重新插拔";
                disconnect();
                return false;
            }
            parseCcidDescriptor(mConn.getRawDescriptors());

            // 1. Check slot status
            byte[] stResp = sendCcidPacket(MSG_GET_SLOT_STATUS, (byte) 0, (byte) 0, (byte) 0, null);
            if (stResp != null && stResp.length >= 10) {
                int iccStatus = stResp[7] & 0x03;
                if (iccStatus == 2) {
                    mLastError = "USB 读卡器 (" + target.displayName + ") 未检测到卡片，请检查 eSTK 是否插紧";
                    disconnect();
                    return false;
                }
            }

            // 2. Power on ICC (Auto -> 3.0V -> 1.8V -> 5.0V), with 1 full retry cycle
            byte[] voltages = new byte[] { 0x00, 0x02, 0x03, 0x01 };
            byte[] atr = null;
            for (int round = 0; round < 2 && atr == null; round++) {
                if (round > 0) {
                    try { Thread.sleep(220); } catch (InterruptedException ignored) {}
                }
                for (byte v : voltages) {
                    byte[] pwrResp = sendCcidPacket(MSG_ICC_POWER_ON, v, (byte) 0, (byte) 0, null);
                    if (pwrResp != null && pwrResp.length >= 10) {
                        int cmdStatus = (pwrResp[7] >> 6) & 0x03;
                        int iccStatus = pwrResp[7] & 0x03;
                        int dlen = readLe32(pwrResp, 1);
                        if (cmdStatus == 0 && dlen > 0 && pwrResp.length >= 10 + dlen) {
                            atr = Arrays.copyOfRange(pwrResp, 10, 10 + dlen);
                            break;
                        }
                        if (iccStatus == 2) {
                            mLastError = "USB 读卡器未检测到卡片";
                            disconnect();
                            return false;
                        }
                    }
                    try { sendCcidPacket(MSG_ICC_POWER_OFF, (byte) 0, (byte) 0, (byte) 0, null); } catch (Throwable ignored) {}
                    try { Thread.sleep(70); } catch (InterruptedException ignored) {}
                }
            }

            if (atr == null || atr.length == 0) {
                mLastError = "USB 读卡器上电失败（未收到 ATR），请确认卡片方向与接触良好";
                disconnect();
                return false;
            }

            mLastAtrHex = OmapiBridge.toHex(atr);
            mProtocolT1 = detectT1FromAtr(atr);
            try { Thread.sleep(40); } catch (InterruptedException ignored) {}
            return true;
        } catch (Throwable t) {
            mLastError = "连接 USB 读卡器异常: " + t.getMessage();
            disconnect();
            return false;
        }
    }

    public synchronized void disconnect() {
        if (mConn != null && mClaimed) {
            try {
                closeLogicalChannel();
            } catch (Throwable ignored) {}
            try {
                sendCcidPacket(MSG_ICC_POWER_OFF, (byte) 0, (byte) 0, (byte) 0, null);
                mLastPowerOffMs = System.currentTimeMillis();
            } catch (Throwable ignored) {}
            try {
                mConn.releaseInterface(mTarget.ccidInterface);
            } catch (Throwable ignored) {}
        }
        mClaimed = false;
        mLogicalChannel = 0;
        mManagedChannel = false;
        if (mConn != null) {
            try { mConn.close(); } catch (Throwable ignored) {}
            mConn = null;
        }
    }

    public synchronized int openLogicalChannel(byte[] aid) {
        if (mConn == null || !mClaimed) {
            mLastError = "USB 读卡器尚未连接";
            return -1;
        }
        closeLogicalChannel();

        int ch = 0;
        boolean managed = false;
        // Try MANAGE CHANNEL OPEN (00 70 00 00 01)
        byte[] mcResp = transmitRawApdu(new byte[] { 0x00, 0x70, 0x00, 0x00, 0x01 });
        if (mcResp != null && mcResp.length >= 3
                && (mcResp[mcResp.length - 2] & 0xFF) == 0x90
                && (mcResp[mcResp.length - 1] & 0xFF) == 0x00) {
            int assigned = mcResp[0] & 0xFF;
            if (assigned >= 1 && assigned <= 3) {
                ch = assigned;
                managed = true;
            }
        }

        // Build SELECT by AID on chosen channel (CLA = ch, INS = A4, P1 = 04, P2 = 00, Lc, AID, Le = 00)
        byte[] select = new byte[5 + aid.length + 1];
        select[0] = (byte) (ch & 0x03);
        select[1] = (byte) 0xA4;
        select[2] = 0x04;
        select[3] = 0x00;
        select[4] = (byte) aid.length;
        System.arraycopy(aid, 0, select, 5, aid.length);
        select[5 + aid.length] = 0x00;

        byte[] selResp = transmitRawApdu(select);
        if (selResp == null || selResp.length < 2) {
            if (managed) {
                try { transmitRawApdu(new byte[] { 0x00, 0x70, (byte) 0x80, (byte) ch, 0x00 }); } catch (Throwable ignored) {}
            }
            mLastError = "USB 读卡器选择 ISD-R 失败（卡片无响应）";
            return -1;
        }

        int sw1 = selResp[selResp.length - 2] & 0xFF;
        int sw2 = selResp[selResp.length - 1] & 0xFF;
        if (sw1 != 0x90 || sw2 != 0x00) {
            if (managed) {
                try { transmitRawApdu(new byte[] { 0x00, 0x70, (byte) 0x80, (byte) ch, 0x00 }); } catch (Throwable ignored) {}
            }
            if ((sw1 == 0x6A && sw2 == 0x82) || (sw1 == 0x6A && sw2 == 0x81)) {
                mLastError = "USB 读卡器中的卡片不是 eUICC/eSTK 卡（未找到 ISD-R 应用）";
            } else {
                mLastError = String.format(Locale.US, "USB 读卡器选择 ISD-R 被拒 (SW=%02X%02X)", sw1, sw2);
            }
            return -1;
        }

        mLogicalChannel = ch;
        mManagedChannel = managed;
        mLastAid = Arrays.copyOf(aid, aid.length);
        // Return 0 so lpac keeps standard CLA 0x80; transmit() applies mLogicalChannel cleanly.
        return 0;
    }

    public synchronized void closeLogicalChannel() {
        if (mConn != null && mClaimed && mManagedChannel && mLogicalChannel >= 1 && mLogicalChannel <= 3) {
            try {
                transmitRawApdu(new byte[] { 0x00, 0x70, (byte) 0x80, (byte) mLogicalChannel, 0x00 });
            } catch (Throwable ignored) {}
        }
        mLogicalChannel = 0;
        mManagedChannel = false;
    }

    public synchronized byte[] transmitForLpac(byte[] tx) {
        if (mConn == null || !mClaimed || tx == null || tx.length < 4) {
            mLastError = "USB 读卡器通道未就绪";
            return null;
        }
        byte[] patched = Arrays.copyOf(tx, tx.length);
        if (mLogicalChannel >= 1 && mLogicalChannel <= 3) {
            patched[0] = (byte) ((patched[0] & 0xFC) | (mLogicalChannel & 0x03));
        }
        byte[] resp = transmitRawApdu(patched);
        if (resp == null && !mInSoftReopen && mTarget != null && mLastAid != null) {
            // Borrowed from vohive-rs ccid soft_reopen: recover transient USB CCID stalls cleanly
            if (softReopen()) {
                byte[] retryPatched = Arrays.copyOf(tx, tx.length);
                if (mLogicalChannel >= 1 && mLogicalChannel <= 3) {
                    retryPatched[0] = (byte) ((retryPatched[0] & 0xFC) | (mLogicalChannel & 0x03));
                }
                resp = transmitRawApdu(retryPatched);
            }
        }
        return resp;
    }

    public synchronized boolean softReopen() {
        if (mInSoftReopen || mTarget == null) return false;
        mInSoftReopen = true;
        UsbReaderDevice savedTarget = mTarget;
        byte[] savedAid = mLastAid != null ? Arrays.copyOf(mLastAid, mLastAid.length) : null;
        try {
            Log.w(TAG, "USB CCID soft_reopen triggered for " + savedTarget.displayName);
            disconnect();
            try { Thread.sleep(220); } catch (InterruptedException ignored) { Thread.currentThread().interrupt(); }
            if (!connect(savedTarget)) return false;
            if (savedAid != null && openLogicalChannel(savedAid) < 0) return false;
            return true;
        } finally {
            mInSoftReopen = false;
        }
    }

    private byte[] transmitRawApdu(byte[] apdu) {
        if (apdu == null || apdu.length < 4) return null;

        byte cla = apdu[0];
        byte[] toSend = apdu;
        boolean isTpduT0 = (!mProtocolT1) && ((mExchangeLevel & (FEATURE_SHORT_APDU | FEATURE_EXTENDED_APDU)) == 0);

        if (isTpduT0) {
            if (apdu.length == 4) {
                // Case 1: append Le=0x00
                toSend = new byte[] { apdu[0], apdu[1], apdu[2], apdu[3], 0x00 };
            } else if (apdu.length > 5) {
                int lc = apdu[4] & 0xFF;
                if (apdu.length == 5 + lc + 1) {
                    // Case 4: strip trailing Le for TPDU T=0; response fetched via 61 xx GET RESPONSE
                    toSend = Arrays.copyOf(apdu, 5 + lc);
                }
            }
        }

        byte[] resp = xfrBlock(toSend);
        if (resp == null || resp.length < 2) return null;

        int sw1 = resp[resp.length - 2] & 0xFF;
        int sw2 = resp[resp.length - 1] & 0xFF;

        // Handle 6C XX (Wrong Le): immediately resend with Le = sw2
        if (sw1 == 0x6C && toSend.length == 5) {
            byte[] retry = Arrays.copyOf(toSend, 5);
            retry[4] = (byte) sw2;
            resp = xfrBlock(retry);
            if (resp == null || resp.length < 2) return null;
            sw1 = resp[resp.length - 2] & 0xFF;
            sw2 = resp[resp.length - 1] & 0xFF;
        }

        // Handle 61 XX (More bytes available): loop GET RESPONSE
        if (sw1 == 0x61) {
            ByteArrayOutputStream acc = new ByteArrayOutputStream();
            if (resp.length > 2) {
                acc.write(resp, 0, resp.length - 2);
            }
            int guard = 0;
            while (sw1 == 0x61 && guard++ < 16) {
                byte getRespCla = (byte) (cla & 0x03); // preserve logical channel bits
                byte[] gr = new byte[] { getRespCla, (byte) 0xC0, 0x00, 0x00, (byte) sw2 };
                byte[] chunk = xfrBlock(gr);
                if (chunk == null || chunk.length < 2) {
                    mLastError = "USB GET RESPONSE 中断";
                    return null;
                }
                if (chunk.length > 2) {
                    acc.write(chunk, 0, chunk.length - 2);
                }
                sw1 = chunk[chunk.length - 2] & 0xFF;
                sw2 = chunk[chunk.length - 1] & 0xFF;
            }
            acc.write(sw1);
            acc.write(sw2);
            return acc.toByteArray();
        }

        return resp;
    }

    private byte[] xfrBlock(byte[] payload) {
        byte[] resp = sendCcidPacket(MSG_XFR_BLOCK, (byte) 0x00, (byte) 0x00, (byte) 0x00, payload);
        if (resp == null || resp.length < 10) {
            mLastError = "USB XfrBlock 无响应";
            return null;
        }
        int cmdStatus = (resp[7] >> 6) & 0x03;
        int err = resp[8] & 0xFF;
        if (cmdStatus != 0) {
            mLastError = String.format(Locale.US, "USB CCID 传输错误 (status=%d, err=0x%02X)", cmdStatus, err);
            return null;
        }
        int dlen = readLe32(resp, 1);
        if (dlen < 0 || resp.length < 10 + dlen) {
            mLastError = "USB CCID 返回长度异常 (" + dlen + ")";
            return null;
        }
        return Arrays.copyOfRange(resp, 10, 10 + dlen);
    }

    private byte[] sendCcidPacket(byte msgType, byte p7, byte p8, byte p9, byte[] data) {
        if (mConn == null || mTarget == null) return null;
        int dlen = (data != null) ? data.length : 0;
        byte seq = ++mSeq;
        byte[] out = new byte[10 + dlen];
        out[0] = msgType;
        out[1] = (byte) (dlen & 0xFF);
        out[2] = (byte) ((dlen >> 8) & 0xFF);
        out[3] = (byte) ((dlen >> 16) & 0xFF);
        out[4] = (byte) ((dlen >> 24) & 0xFF);
        out[5] = 0; // slot 0
        out[6] = seq;
        out[7] = p7;
        out[8] = p8;
        out[9] = p9;
        if (dlen > 0) {
            System.arraycopy(data, 0, out, 10, dlen);
        }

        int offset = 0;
        while (offset < out.length) {
            int chunk = out.length - offset;
            byte[] slice = (offset == 0) ? out : Arrays.copyOfRange(out, offset, out.length);
            int sent = mConn.bulkTransfer(mTarget.epOut, slice, chunk, TIMEOUT_MS);
            if (sent <= 0) {
                return null;
            }
            offset += sent;
        }

        // Read response; handle multi-packet reads AND WTX Time Extension (cmdStatus == 2)
        int maxPkt = Math.max(64, mTarget.epIn.getMaxPacketSize());
        byte[] tmp = new byte[Math.max(512, maxPkt)];

        for (int wtxGuard = 0; wtxGuard < 40; wtxGuard++) {
            ByteArrayOutputStream buf = new ByteArrayOutputStream();
            int expectedTotal = -1;
            while (true) {
                int r = mConn.bulkTransfer(mTarget.epIn, tmp, tmp.length, TIMEOUT_MS);
                if (r < 0) return null;
                if (r == 0) {
                    if (expectedTotal > 0 && buf.size() >= expectedTotal) break;
                    return null;
                }
                buf.write(tmp, 0, r);
                if (expectedTotal < 0 && buf.size() >= 10) {
                    byte[] cur = buf.toByteArray();
                    expectedTotal = 10 + readLe32(cur, 1);
                }
                if (expectedTotal >= 10 && buf.size() >= expectedTotal) {
                    break;
                }
            }
            byte[] full = buf.toByteArray();
            if (full.length < 10) return null;
            // Ignore stale packets with wrong seq if any
            if (full[6] != seq) continue;
            int cmdStatus = (full[7] >> 6) & 0x03;
            if (cmdStatus == 2) {
                // Time Extension Requested (WTX) — keep waiting for final response
                continue;
            }
            return full;
        }
        return null;
    }

    private void parseCcidDescriptor(byte[] raw) {
        mExchangeLevel = FEATURE_TPDU;
        if (raw == null) return;
        int pos = 0;
        while (pos + 2 <= raw.length) {
            int len = raw[pos] & 0xFF;
            int type = raw[pos + 1] & 0xFF;
            if (len < 2 || pos + len > raw.length) break;
            if (type == 0x21 && len >= 44) {
                int features = readLe32(raw, pos + 40);
                mExchangeLevel = features & (FEATURE_TPDU | FEATURE_SHORT_APDU | FEATURE_EXTENDED_APDU);
                if (mExchangeLevel == 0) mExchangeLevel = FEATURE_TPDU;
                return;
            }
            pos += len;
        }
    }

    private static boolean detectT1FromAtr(byte[] atr) {
        if (atr == null || atr.length < 2) return false;
        int t0 = atr[1] & 0xFF;
        int idx = 2;
        if ((t0 & 0x10) != 0) idx++; // TA1
        if ((t0 & 0x20) != 0) idx++; // TB1
        if ((t0 & 0x40) != 0) idx++; // TC1
        if ((t0 & 0x80) != 0 && idx < atr.length) {
            int td1 = atr[idx] & 0xFF;
            int firstProto = td1 & 0x0F;
            return firstProto == 1;
        }
        return false;
    }

    private static int readLe32(byte[] b, int off) {
        return (b[off] & 0xFF)
                | ((b[off + 1] & 0xFF) << 8)
                | ((b[off + 2] & 0xFF) << 16)
                | ((b[off + 3] & 0xFF) << 24);
    }
}
