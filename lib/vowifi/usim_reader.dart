import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../core/models.dart';
import '../core/session_logger.dart';
import '../native/simer_ffi.dart';
import '../native/simer_platform.dart';

export '../native/simer_platform.dart' show SimerCardTransport, UsimAccessDeniedException;

class UsimAuthResult {
  final bool success;
  final bool resync;
  final Uint8List res;
  final Uint8List ck;
  final Uint8List ik;
  final Uint8List auts;

  const UsimAuthResult({
    required this.success,
    this.resync = false,
    required this.res,
    required this.ck,
    required this.ik,
    required this.auts,
  });
}

class UsimReader {
  UsimReader._();

  static const List<String> _usimAidCandidates = [
    'A0000000871002',
    'A0000000871002FFFFFFFF89',
    'A0000000871002FF33FF018900000100',
    'A0000000871002FF86FF0389',
    'A0000000871002FF49FF0189',
  ];

  static String? _lastUsimAidHex;
  static int _lastChannel = 0;

  static String? get cachedUsimAid => _lastUsimAidHex;
  static int get lastChannel => _lastChannel;

  static void clearCachedAid() {
    _lastUsimAidHex = null;
    _lastChannel = 0;
  }

  static int _claForChannel(int ch) {
    if (ch <= 0) return 0x00;
    if (ch <= 3) return ch & 0x03;
    return 0x40 | ((ch - 4) & 0x0F);
  }

  static String _claHex(int ch) => _claForChannel(ch).toRadixString(16).padLeft(2, '0').toUpperCase();

  /// Reads USIM metadata (IMSI, PLMN, MSISDN, SMSC, SPN, ICCID).
  ///
  /// - When [logicalChannelOnly] is `true` (Android OMAPI Option 1B), basic channel
  ///   `MF 3F00` and `EF_DIR 2F00` are NEVER sent; a logical channel is opened directly
  ///   against USIM AID `A0000000871002` with CLA channel-bit encoding. If OMAPI rejects
  ///   access with `SecurityException`, closes any open handle/channel and throws
  ///   [UsimAccessDeniedException] (`OMAPI_SECURITY_DENIED`).
  /// - On Windows with default parameters (`transport == null && !logicalChannelOnly`),
  ///   executes the 100% original synchronous `simer_core.dll` path (zero regression).
  static Future<SimCardInfo?> readCard(
    String readerName, {
    String atr = '',
    bool? logicalChannelOnly,
    String? fallbackIccid,
    SimerCardTransport? transport,
  }) async {
    final useLogicalOnly = logicalChannelOnly ?? SimerPlatform.instance.isOmapiReader(readerName);

    // Zero-regression Windows synchronous PC/SC fast path
    if (transport == null && !useLogicalOnly && Platform.isWindows && !SimerPlatform.instance.isAndroid) {
      return _readCardWindowsSync(readerName, atr: atr, fallbackIccid: fallbackIccid);
    }

    final txp = transport ?? SimerPlatform.instance.cardTransport;
    final h = await _openReaderChecked(txp, readerName);
    if (h <= 0) return null;

    int ch = 0;
    try {
      final realAtr = atr.isNotEmpty ? atr : await txp.getAtr(h);

      if (useLogicalOnly) {
        final disc = await _openUsimLogicalChannelAsync(txp, h);
        if (disc == null) {
          SessionLogger.append('VoWiFi', 'OMAPI 逻辑通道未找到 USIM AID');
          return SimCardInfo(
            readerName: readerName,
            atr: realAtr,
            iccid: fallbackIccid ?? '',
            imsi: '',
            msisdn: '',
            spn: '',
            plmn: '',
            mcc: '',
            mnc: '',
            isEuicc: false,
          );
        }

        _lastUsimAidHex = disc.aid;
        _lastChannel = disc.channel;
        ch = disc.channel;
        SessionLogger.append('VoWiFi', 'OMAPI 逻辑通道就绪：USIM AID ${disc.aid} (ch=$ch)');

        final imsi = await _readImsiAsync(txp, h, ch);
        final mncLen = await _readMncLenAsync(txp, h, ch);
        final msisdn = await _readMsisdnAsync(txp, h, ch);
        final smsc = await _readSmscAsync(txp, h, ch);
        final spn = await _readSpnAsync(txp, h, ch);

        // Try 2FE2 on logical channel (NEVER touch 3F00 MF); fall back to LPAC ICCID when absent
        final cardIccid = await _readIccidLogicalAsync(txp, h, ch);
        final resolvedIccid = cardIccid.isNotEmpty ? cardIccid : (fallbackIccid ?? '');

        final mcc = imsi.length >= 3 ? imsi.substring(0, 3) : '';
        final mnc = (imsi.length >= 3 + mncLen)
            ? imsi.substring(3, 3 + mncLen)
            : (imsi.length >= 5 ? imsi.substring(3, 5) : '');
        final plmn = '$mcc$mnc';

        return SimCardInfo(
          readerName: readerName,
          atr: realAtr,
          iccid: resolvedIccid,
          imsi: imsi,
          msisdn: msisdn,
          smsc: smsc,
          spn: spn,
          plmn: plmn,
          mcc: mcc,
          mnc: mnc,
          isEuicc: false,
        );
      }

      // Full APDU path over async SimerCardTransport (e.g., Android USB CCID or mock transport)
      final rawIccid = await _readIccidBasicAsync(txp, h);
      final iccid = rawIccid.isNotEmpty ? rawIccid : (fallbackIccid ?? '');

      final disc = await _discoverAndSelectUsimAsync(txp, h);
      if (disc == null) {
        SessionLogger.append('VoWiFi', 'EF_DIR 与部分 AID 探测均未找到 USIM');
        return SimCardInfo(
          readerName: readerName,
          atr: realAtr,
          iccid: iccid,
          imsi: '',
          msisdn: '',
          spn: '',
          plmn: '',
          mcc: '',
          mnc: '',
          isEuicc: false,
        );
      }

      _lastUsimAidHex = disc.aid;
      _lastChannel = disc.channel;
      ch = disc.channel;
      SessionLogger.append('VoWiFi', 'EF_DIR：USIM AID ${disc.aid} (ch=$ch)');

      final imsi = await _readImsiAsync(txp, h, ch);
      final mncLen = await _readMncLenAsync(txp, h, ch);
      final msisdn = await _readMsisdnAsync(txp, h, ch);
      final smsc = await _readSmscAsync(txp, h, ch);
      final spn = await _readSpnAsync(txp, h, ch);

      final mcc = imsi.length >= 3 ? imsi.substring(0, 3) : '';
      final mnc = (imsi.length >= 3 + mncLen)
          ? imsi.substring(3, 3 + mncLen)
          : (imsi.length >= 5 ? imsi.substring(3, 5) : '');
      final plmn = '$mcc$mnc';

      return SimCardInfo(
        readerName: readerName,
        atr: realAtr,
        iccid: iccid,
        imsi: imsi,
        msisdn: msisdn,
        smsc: smsc,
        spn: spn,
        plmn: plmn,
        mcc: mcc,
        mnc: mnc,
        isEuicc: false,
      );
    } finally {
      if (ch > 0) {
        try {
          await txp.closeChannel(h, ch);
        } catch (_) {}
      }
      try {
        await txp.closeReader(h);
      } catch (_) {}
    }
  }

  /// Executes 3GPP USIM `AUTHENTICATE (INS=0x88)` for IKEv2 EAP-AKA and IMS AKAv1-MD5.
  static Future<UsimAuthResult?> authenticate(
    String readerName,
    Uint8List rand16,
    Uint8List autn16, {
    bool? logicalChannelOnly,
    SimerCardTransport? transport,
  }) async {
    final useLogicalOnly = logicalChannelOnly ?? SimerPlatform.instance.isOmapiReader(readerName);

    // Zero-regression Windows synchronous PC/SC fast path
    if (transport == null && !useLogicalOnly && Platform.isWindows && !SimerPlatform.instance.isAndroid) {
      return _authenticateWindowsSync(readerName, rand16, autn16);
    }

    final txp = transport ?? SimerPlatform.instance.cardTransport;
    final h = await _openReaderChecked(txp, readerName);
    if (h <= 0) return null;

    int ch = 0;
    try {
      String? aid = _lastUsimAidHex;
      if (useLogicalOnly) {
        final disc = await _openUsimLogicalChannelAsync(txp, h, preferredAid: aid);
        if (disc == null) return null;
        aid = disc.aid;
        ch = disc.channel;
        _lastUsimAidHex = aid;
        _lastChannel = ch;
      } else {
        if (aid != null && await _selectAidAsync(txp, h, aid, 0)) {
          ch = 0;
        } else {
          final disc = await _discoverAndSelectUsimAsync(txp, h);
          if (disc == null) return null;
          aid = disc.aid;
          ch = disc.channel;
          _lastUsimAidHex = aid;
          _lastChannel = ch;
        }
      }

      SessionLogger.append('VoWiFi', '向卡发 AUTHENTICATE（ch=$ch）');
      final cla = _claHex(ch);
      final cmd = '${cla}8800812210${_toHex(rand16)}10${_toHex(autn16)}';
      var resp = await _txAsync(txp, h, cmd, ch: ch);
      if (resp != null && resp.length == 2 && resp[0] == 0x6C) {
        resp = await _txAsync(txp, h, '${cmd}00', ch: ch);
      } else if (resp != null && resp.length == 2 && resp[0] == 0x61) {
        final leHex = resp[1].toRadixString(16).padLeft(2, '0').toUpperCase();
        resp = await _txAsync(txp, h, '${cla}C00000$leHex', ch: ch);
      }
      return _parseAuthResponse(resp);
    } finally {
      if (ch > 0) {
        try {
          await txp.closeChannel(h, ch);
        } catch (_) {}
      }
      try {
        await txp.closeReader(h);
      } catch (_) {}
    }
  }

  /* ========================================================================
   * Async SimerCardTransport Helpers (Android OMAPI / USB CCID / Unit Tests)
   * ======================================================================== */

  static Future<int> _openReaderChecked(SimerCardTransport txp, String readerName) async {
    try {
      return await txp.openReader(readerName);
    } on UsimAccessDeniedException {
      rethrow;
    } on PlatformException catch (e) {
      _rethrowIfAccessDenied(e);
    }
  }

  static Never _rethrowIfAccessDenied(PlatformException e) {
    final code = e.code.toUpperCase();
    final msg = (e.message ?? '').toUpperCase();
    if (code == 'OMAPI_SECURITY_DENIED' ||
        code.contains('SECURITY') ||
        msg.contains('OMAPI_SECURITY_DENIED') ||
        msg.contains('SECURITYEXCEPTION')) {
      throw UsimAccessDeniedException(
        'OMAPI_SECURITY_DENIED',
        e.message ?? 'OMAPI 访问被拒绝',
      );
    }
    throw e;
  }

  static Future<({String aid, int channel})?> _openUsimLogicalChannelAsync(
    SimerCardTransport txp,
    int h, {
    String? preferredAid,
  }) async {
    final ordered = <String>[
      if (preferredAid != null && preferredAid.isNotEmpty) preferredAid,
      for (final a in _usimAidCandidates)
        if (a != preferredAid) a,
    ];
    for (final aid in ordered) {
      try {
        final ch = await txp.openChannel(h, aid);
        if (ch > 0) {
          return (aid: aid, channel: ch);
        }
      } on UsimAccessDeniedException {
        rethrow;
      } on PlatformException catch (e) {
        _rethrowIfAccessDenied(e);
      }
    }
    return null;
  }

  static Future<({String aid, int channel})?> _discoverAndSelectUsimAsync(
    SimerCardTransport txp,
    int h,
  ) async {
    final mf = await _selectFileAsync(txp, h, '3F00');
    if (mf.ok) {
      final dir = await _selectFileAsync(txp, h, '2F00');
      if (dir.ok) {
        final recInfo = _parseFcpLinearRecord(dir.fcp);
        final recLen = recInfo.recLen > 0 ? recInfo.recLen : 0;
        final maxRec = recInfo.recCount > 0 ? recInfo.recCount.clamp(1, 12) : 8;
        final lensToTry = <String>[
          if (recLen > 0) recLen.toRadixString(16).padLeft(2, '0').toUpperCase(),
          '00',
          '26',
        ];
        for (int rec = 1; rec <= maxRec; rec++) {
          final recHex = rec.toRadixString(16).padLeft(2, '0').toUpperCase();
          Uint8List? r;
          for (final le in lensToTry) {
            final cand = await _txAsync(txp, h, '00B2${recHex}04$le');
            if (cand != null && cand.length >= 4 && _isOkSw(cand)) {
              r = cand;
              break;
            }
          }
          if (r == null) break;
          final hex = _toHex(r.sublist(0, r.length - 2));
          final extracted = _extractAidFromEfDirHex(hex);
          if (extracted != null && await _selectAidAsync(txp, h, extracted, 0)) {
            return (aid: extracted, channel: 0);
          }
        }
      } else {
        SessionLogger.append('VoWiFi', 'EF_DIR：选 2F00 → SW ${dir.sw}');
      }
    } else {
      SessionLogger.append('VoWiFi', 'EF_DIR：选 MF → SW ${mf.sw}');
    }

    SessionLogger.append('VoWiFi', 'EF_DIR：没读到 USIM AID，按部分 AID / 换 P2 再试');
    for (final aid in _usimAidCandidates) {
      if (await _selectAidAsync(txp, h, aid, 0)) {
        return (aid: aid, channel: 0);
      }
    }
    return _openUsimLogicalChannelAsync(txp, h);
  }

  static Future<bool> _selectAidAsync(SimerCardTransport txp, int h, String aidHex, int ch) async {
    final cla = _claHex(ch);
    final len = (aidHex.length ~/ 2).toRadixString(16).padLeft(2, '0').toUpperCase();
    for (final p2 in const ['04', '00', '0C']) {
      for (final le in const ['00', '']) {
        final r = await _txAsync(txp, h, '${cla}A404$p2$len$aidHex$le', ch: ch);
        if (_isOkSw(r)) return true;
      }
    }
    return false;
  }

  static Future<({bool ok, Uint8List fcp, String sw})> _selectFileAsync(
    SimerCardTransport txp,
    int h,
    String fidHex, {
    int ch = 0,
  }) async {
    final cla = _claHex(ch);
    String lastSw = 'NONE';
    for (final cmd in [
      '${cla}A4000402${fidHex}00',
      '${cla}A4000402$fidHex',
      '${cla}A4000C02$fidHex',
      '${cla}A4000002$fidHex',
    ]) {
      final r = await _txAsync(txp, h, cmd, ch: ch);
      if (r != null && r.length >= 2) {
        final sw1 = r[r.length - 2];
        final sw2 = r[r.length - 1];
        lastSw = _swHex(sw1, sw2);
        if (_isOkSw(r)) {
          return (ok: true, fcp: Uint8List.fromList(r.sublist(0, r.length - 2)), sw: lastSw);
        }
      }
    }
    return (ok: false, fcp: Uint8List(0), sw: lastSw);
  }

  static Future<Uint8List?> _readBinaryAsync(
    SimerCardTransport txp,
    int h,
    String fidHex,
    int fallbackLen, {
    int ch = 0,
  }) async {
    final sel = await _selectFileAsync(txp, h, fidHex, ch: ch);
    if (!sel.ok) return null;
    final cla = _claHex(ch);
    final len = _parseFcpFileSize(sel.fcp, fallbackLen).clamp(1, 255);
    var r = await _txAsync(
      txp,
      h,
      '${cla}B00000${len.toRadixString(16).padLeft(2, '0').toUpperCase()}',
      ch: ch,
    );
    if (r == null || !_isOkSw(r)) {
      r = await _txAsync(txp, h, '${cla}B0000000', ch: ch);
    }
    if (r == null || r.length < 2 || !_isOkSw(r)) return null;
    return Uint8List.fromList(r.sublist(0, r.length - 2));
  }

  static Future<String> _readIccidBasicAsync(SimerCardTransport txp, int h) async {
    await _selectFileAsync(txp, h, '3F00');
    final b = await _readBinaryAsync(txp, h, '2FE2', 10);
    if (b == null) return '';
    return _decodeBcdSwapped(b);
  }

  static Future<String> _readIccidLogicalAsync(SimerCardTransport txp, int h, int ch) async {
    // Strictly never selects 3F00; attempts 2FE2 only on logical channel and ignores 6A82.
    final b = await _readBinaryAsync(txp, h, '2FE2', 10, ch: ch);
    if (b == null) return '';
    return _decodeBcdSwapped(b);
  }

  static Future<String> _readImsiAsync(SimerCardTransport txp, int h, int ch) async {
    final b = await _readBinaryAsync(txp, h, '6F07', 9, ch: ch);
    if (b == null || b.length < 2) return '';
    final raw = _decodeBcdSwapped(Uint8List.fromList(b.sublist(1)));
    return raw.length > 1 ? raw.substring(1) : raw;
  }

  static Future<int> _readMncLenAsync(SimerCardTransport txp, int h, int ch) async {
    final b = await _readBinaryAsync(txp, h, '6FAD', 4, ch: ch);
    if (b != null && b.length >= 4 && (b[3] == 2 || b[3] == 3)) return b[3];
    return 2;
  }

  static Future<String> _readSpnAsync(SimerCardTransport txp, int h, int ch) async {
    final b = await _readBinaryAsync(txp, h, '6F46', 17, ch: ch);
    if (b == null || b.length < 2) return '';
    final chars = b.sublist(1).where((c) => c >= 0x20 && c <= 0x7E).toList();
    return String.fromCharCodes(chars).trim();
  }

  static Future<String> _readMsisdnAsync(SimerCardTransport txp, int h, int ch) async {
    var sel = await _selectFileAsync(txp, h, '6F40', ch: ch);
    if (!sel.ok) sel = await _selectFileAsync(txp, h, '6F3C', ch: ch);
    if (!sel.ok) return '';
    final recLen = _parseFcpLinearRecord(sel.fcp).recLen;
    final le = (recLen > 0 && recLen <= 255)
        ? recLen.toRadixString(16).padLeft(2, '0').toUpperCase()
        : '20';
    final cla = _claHex(ch);
    var r = await _txAsync(txp, h, '${cla}B20104$le', ch: ch);
    if (r == null || !_isOkSw(r)) r = await _txAsync(txp, h, '${cla}B2010400', ch: ch);
    return _decodeMsisdnRecord(r);
  }

  static Future<String> _readSmscAsync(SimerCardTransport txp, int h, int ch) async {
    final sel = await _selectFileAsync(txp, h, '6F42', ch: ch);
    if (!sel.ok) return '';
    final recLen = _parseFcpLinearRecord(sel.fcp).recLen;
    final le = (recLen > 0 && recLen <= 255)
        ? recLen.toRadixString(16).padLeft(2, '0').toUpperCase()
        : '28';
    final cla = _claHex(ch);
    var r = await _txAsync(txp, h, '${cla}B20104$le', ch: ch);
    if (r == null || !_isOkSw(r)) r = await _txAsync(txp, h, '${cla}B2010400', ch: ch);
    return _decodeSmscRecord(r);
  }

  static Future<Uint8List?> _txAsync(
    SimerCardTransport txp,
    int h,
    String apduHex, {
    int ch = 0,
  }) async {
    try {
      final hex = await txp.transmit(h, apduHex, channel: ch);
      if (hex == null || hex.isEmpty) return null;
      return _fromHex(hex);
    } on UsimAccessDeniedException {
      rethrow;
    } on PlatformException catch (e) {
      _rethrowIfAccessDenied(e);
    }
  }

  /* ========================================================================
   * Windows Synchronous PC/SC Path (100% Zero-Regression Legacy Fast Path)
   * ======================================================================== */

  static SimCardInfo? _readCardWindowsSync(
    String readerName, {
    String atr = '',
    String? fallbackIccid,
  }) {
    final ffi = SimerFfi.instance;
    final h = ffi.openReader(readerName);
    if (h == nullptr) return null;
    int ch = 0;
    try {
      final realAtr = atr.isNotEmpty ? atr : ffi.getAtr(h);
      final rawIccid = _readIccid(ffi, h);
      final iccid = rawIccid.isNotEmpty ? rawIccid : (fallbackIccid ?? '');

      final disc = _discoverAndSelectUsim(ffi, h);
      if (disc == null) {
        SessionLogger.append('VoWiFi', 'EF_DIR 与部分 AID 探测均未找到 USIM');
        return SimCardInfo(
          readerName: readerName,
          atr: realAtr,
          iccid: iccid,
          imsi: '',
          msisdn: '',
          spn: '',
          plmn: '',
          mcc: '',
          mnc: '',
          isEuicc: false,
        );
      }

      _lastUsimAidHex = disc.aid;
      _lastChannel = disc.channel;
      ch = disc.channel;
      SessionLogger.append('VoWiFi', 'EF_DIR：USIM AID ${disc.aid} (ch=$ch)');

      final imsi = _readImsi(ffi, h, ch);
      final mncLen = _readMncLen(ffi, h, ch);
      final msisdn = _readMsisdn(ffi, h, ch);
      final smsc = _readSmsc(ffi, h, ch);
      final spn = _readSpn(ffi, h, ch);

      final mcc = imsi.length >= 3 ? imsi.substring(0, 3) : '';
      final mnc = (imsi.length >= 3 + mncLen)
          ? imsi.substring(3, 3 + mncLen)
          : (imsi.length >= 5 ? imsi.substring(3, 5) : '');
      final plmn = '$mcc$mnc';

      return SimCardInfo(
        readerName: readerName,
        atr: realAtr,
        iccid: iccid,
        imsi: imsi,
        msisdn: msisdn,
        smsc: smsc,
        spn: spn,
        plmn: plmn,
        mcc: mcc,
        mnc: mnc,
        isEuicc: false,
      );
    } finally {
      if (ch > 0) ffi.closeChannel(h, ch);
      ffi.closeReader(h);
    }
  }

  static UsimAuthResult? _authenticateWindowsSync(
    String readerName,
    Uint8List rand16,
    Uint8List autn16,
  ) {
    final ffi = SimerFfi.instance;
    final h = ffi.openReader(readerName);
    if (h == nullptr) return null;
    int ch = 0;
    try {
      var aid = _lastUsimAidHex;
      if (aid != null && _selectAid(ffi, h, aid, 0)) {
        ch = 0;
      } else {
        final disc = _discoverAndSelectUsim(ffi, h);
        if (disc == null) return null;
        aid = disc.aid;
        ch = disc.channel;
        _lastUsimAidHex = aid;
        _lastChannel = ch;
      }

      SessionLogger.append('VoWiFi', '向卡发 AUTHENTICATE（ch=$ch）');
      final cla = _claHex(ch);
      final cmd = '${cla}8800812210${_toHex(rand16)}10${_toHex(autn16)}';
      var resp = _tx(ffi, h, cmd);
      if (resp != null && resp.length == 2 && resp[0] == 0x6C) {
        resp = _tx(ffi, h, '${cmd}00');
      }
      return _parseAuthResponse(resp);
    } finally {
      if (ch > 0) ffi.closeChannel(h, ch);
      ffi.closeReader(h);
    }
  }

  static ({String aid, int channel})? _discoverAndSelectUsim(SimerFfi ffi, Pointer<Void> h) {
    final mf = _selectFile(ffi, h, '3F00');
    if (mf.ok) {
      final dir = _selectFile(ffi, h, '2F00');
      if (dir.ok) {
        final recInfo = _parseFcpLinearRecord(dir.fcp);
        final recLen = recInfo.recLen > 0 ? recInfo.recLen : 0;
        final maxRec = recInfo.recCount > 0 ? recInfo.recCount.clamp(1, 12) : 8;
        final lensToTry = <String>[
          if (recLen > 0) recLen.toRadixString(16).padLeft(2, '0').toUpperCase(),
          '00',
          '26',
        ];
        for (int rec = 1; rec <= maxRec; rec++) {
          final recHex = rec.toRadixString(16).padLeft(2, '0').toUpperCase();
          Uint8List? r;
          for (final le in lensToTry) {
            final cand = _tx(ffi, h, '00B2${recHex}04$le');
            if (cand != null && cand.length >= 4 && _isOkSw(cand)) {
              r = cand;
              break;
            }
          }
          if (r == null) break;
          final hex = _toHex(r.sublist(0, r.length - 2));
          final extracted = _extractAidFromEfDirHex(hex);
          if (extracted != null && _selectAid(ffi, h, extracted, 0)) {
            return (aid: extracted, channel: 0);
          }
        }
      } else {
        SessionLogger.append('VoWiFi', 'EF_DIR：选 2F00 → SW ${dir.sw}');
      }
    } else {
      SessionLogger.append('VoWiFi', 'EF_DIR：选 MF → SW ${mf.sw}');
    }

    SessionLogger.append('VoWiFi', 'EF_DIR：没读到 USIM AID，按部分 AID / 换 P2 再试');
    for (final aid in _usimAidCandidates) {
      if (_selectAid(ffi, h, aid, 0)) {
        return (aid: aid, channel: 0);
      }
    }

    for (final aid in _usimAidCandidates) {
      final ch = ffi.openChannel(h, aid);
      if (ch > 0) {
        return (aid: aid, channel: ch);
      }
    }
    return null;
  }

  static bool _selectAid(SimerFfi ffi, Pointer<Void> h, String aidHex, int ch) {
    final cla = _claHex(ch);
    final len = (aidHex.length ~/ 2).toRadixString(16).padLeft(2, '0').toUpperCase();
    for (final p2 in const ['04', '00', '0C']) {
      for (final le in const ['00', '']) {
        final r = _tx(ffi, h, '${cla}A404$p2$len$aidHex$le');
        if (_isOkSw(r)) return true;
      }
    }
    return false;
  }

  static ({bool ok, Uint8List fcp, String sw}) _selectFile(
    SimerFfi ffi,
    Pointer<Void> h,
    String fidHex, {
    int ch = 0,
  }) {
    final cla = _claHex(ch);
    String lastSw = 'NONE';
    for (final cmd in [
      '${cla}A4000402${fidHex}00',
      '${cla}A4000402$fidHex',
      '${cla}A4000C02$fidHex',
      '${cla}A4000002$fidHex',
    ]) {
      final r = _tx(ffi, h, cmd);
      if (r != null && r.length >= 2) {
        final sw1 = r[r.length - 2];
        final sw2 = r[r.length - 1];
        lastSw = _swHex(sw1, sw2);
        if (_isOkSw(r)) {
          return (ok: true, fcp: Uint8List.fromList(r.sublist(0, r.length - 2)), sw: lastSw);
        }
      }
    }
    return (ok: false, fcp: Uint8List(0), sw: lastSw);
  }

  static Uint8List? _readBinary(
    SimerFfi ffi,
    Pointer<Void> h,
    String fidHex,
    int fallbackLen, {
    int ch = 0,
  }) {
    final sel = _selectFile(ffi, h, fidHex, ch: ch);
    if (!sel.ok) return null;
    final cla = _claHex(ch);
    final len = _parseFcpFileSize(sel.fcp, fallbackLen).clamp(1, 255);
    var r = _tx(ffi, h, '${cla}B00000${len.toRadixString(16).padLeft(2, '0').toUpperCase()}');
    if (r == null || !_isOkSw(r)) {
      r = _tx(ffi, h, '${cla}B0000000');
    }
    if (r == null || r.length < 2 || !_isOkSw(r)) return null;
    return Uint8List.fromList(r.sublist(0, r.length - 2));
  }

  static String _readIccid(SimerFfi ffi, Pointer<Void> h) {
    _selectFile(ffi, h, '3F00');
    final b = _readBinary(ffi, h, '2FE2', 10);
    if (b == null) return '';
    return _decodeBcdSwapped(b);
  }

  static String _readImsi(SimerFfi ffi, Pointer<Void> h, int ch) {
    final b = _readBinary(ffi, h, '6F07', 9, ch: ch);
    if (b == null || b.length < 2) return '';
    final raw = _decodeBcdSwapped(Uint8List.fromList(b.sublist(1)));
    return raw.length > 1 ? raw.substring(1) : raw;
  }

  static int _readMncLen(SimerFfi ffi, Pointer<Void> h, int ch) {
    final b = _readBinary(ffi, h, '6FAD', 4, ch: ch);
    if (b != null && b.length >= 4 && (b[3] == 2 || b[3] == 3)) return b[3];
    return 2;
  }

  static String _readSpn(SimerFfi ffi, Pointer<Void> h, int ch) {
    final b = _readBinary(ffi, h, '6F46', 17, ch: ch);
    if (b == null || b.length < 2) return '';
    final chars = b.sublist(1).where((c) => c >= 0x20 && c <= 0x7E).toList();
    return String.fromCharCodes(chars).trim();
  }

  static String _readMsisdn(SimerFfi ffi, Pointer<Void> h, int ch) {
    var sel = _selectFile(ffi, h, '6F3C', ch: ch);
    if (!sel.ok) sel = _selectFile(ffi, h, '6F40', ch: ch);
    if (!sel.ok) return '';
    final recLen = _parseFcpLinearRecord(sel.fcp).recLen;
    final le = (recLen > 0 && recLen <= 255)
        ? recLen.toRadixString(16).padLeft(2, '0').toUpperCase()
        : '20';
    final cla = _claHex(ch);
    var r = _tx(ffi, h, '${cla}B20104$le');
    if (r == null || !_isOkSw(r)) r = _tx(ffi, h, '${cla}B2010400');
    return _decodeMsisdnRecord(r);
  }

  static String _readSmsc(SimerFfi ffi, Pointer<Void> h, int ch) {
    final sel = _selectFile(ffi, h, '6F42', ch: ch);
    if (!sel.ok) return '';
    final recLen = _parseFcpLinearRecord(sel.fcp).recLen;
    final le = (recLen > 0 && recLen <= 255)
        ? recLen.toRadixString(16).padLeft(2, '0').toUpperCase()
        : '28';
    final cla = _claHex(ch);
    var r = _tx(ffi, h, '${cla}B20104$le');
    if (r == null || !_isOkSw(r)) r = _tx(ffi, h, '${cla}B2010400');
    return _decodeSmscRecord(r);
  }

  static Uint8List? _tx(SimerFfi ffi, Pointer<Void> h, String apduHex) {
    final hex = ffi.transmitHex(h, apduHex);
    if (hex == null || hex.isEmpty) return null;
    return _fromHex(hex);
  }

  /* ========================================================================
   * Shared Parsers & Binary Decoders
   * ======================================================================== */

  static UsimAuthResult? _parseAuthResponse(Uint8List? resp) {
    if (resp == null || resp.length < 2) return null;
    final sw1 = resp[resp.length - 2];
    final sw2 = resp[resp.length - 1];
    if (sw1 != 0x90 || sw2 != 0x00) {
      SessionLogger.append('VoWiFi', 'AUTHENTICATE 异常 SW ${_swHex(sw1, sw2)}');
      return null;
    }
    final body = resp.sublist(0, resp.length - 2);
    SessionLogger.append('VoWiFi', '卡回 SW 9000，${body.length} 字节');

    if (body.isEmpty) return null;
    if (body[0] == 0xDB && body.length > 2) {
      int off = 1;
      final resLen = body[off++];
      if (off + resLen >= body.length) return null;
      final res = Uint8List.fromList(body.sublist(off, off + resLen));
      off += resLen;
      final ckLen = body[off++];
      if (off + ckLen >= body.length) return null;
      final ck = Uint8List.fromList(body.sublist(off, off + ckLen));
      off += ckLen;
      final ikLen = body[off++];
      if (off + ikLen > body.length) return null;
      final ik = Uint8List.fromList(body.sublist(off, off + ikLen));
      return UsimAuthResult(success: true, res: res, ck: ck, ik: ik, auts: Uint8List(0));
    }
    if (body[0] == 0xDC && body.length > 2) {
      final autsLen = body[1];
      if (2 + autsLen > body.length) return null;
      final auts = Uint8List.fromList(body.sublist(2, 2 + autsLen));
      return UsimAuthResult(
        success: false,
        resync: true,
        res: Uint8List(0),
        ck: Uint8List(0),
        ik: Uint8List(0),
        auts: auts,
      );
    }
    return null;
  }

  static String _decodeMsisdnRecord(Uint8List? r) {
    if (r == null || r.length < 16 || !_isOkSw(r)) return '';
    final rec = r.sublist(0, r.length - 2);
    final numStart = rec.length - 14;
    if (numStart < 0) return '';
    final bcdLen = rec[numStart];
    if (bcdLen < 2 || bcdLen > 11 || numStart + 1 + bcdLen > rec.length) return '';
    final tonNpi = rec[numStart + 1];
    final digits = _decodeBcdSwapped(
      Uint8List.fromList(rec.sublist(numStart + 2, numStart + 1 + bcdLen)),
    );
    return (tonNpi == 0x91 && !digits.startsWith('+')) ? '+$digits' : digits;
  }

  static String _decodeSmscRecord(Uint8List? r) {
    if (r == null || r.length < 28 || !_isOkSw(r)) return '';
    final rec = r.sublist(0, r.length - 2);
    final scaOff = rec.length - 15;
    if (scaOff < 0) return '';
    final scaLen = rec[scaOff];
    if (scaLen < 2 || scaLen > 11 || scaOff + 1 + scaLen > rec.length) return '';
    final tonNpi = rec[scaOff + 1];
    final digits = _decodeBcdSwapped(
      Uint8List.fromList(rec.sublist(scaOff + 2, scaOff + 1 + scaLen)),
    );
    return (tonNpi == 0x91 && !digits.startsWith('+')) ? '+$digits' : digits;
  }

  static String? _extractAidFromEfDirHex(String hex) {
    final idx = hex.indexOf('A0000000871002');
    if (idx >= 2) {
      final lenByte = int.tryParse(hex.substring(idx - 2, idx), radix: 16) ?? 0;
      if (lenByte >= 7 && lenByte <= 16 && idx + lenByte * 2 <= hex.length) {
        return hex.substring(idx, idx + lenByte * 2);
      }
    }
    if (idx >= 0) {
      var end = idx + 14;
      while (end + 2 <= hex.length && end - idx < 32) {
        final b = hex.substring(end, end + 2);
        if (b == '50' || b == 'FF') break;
        end += 2;
      }
      return hex.substring(idx, end);
    }
    return null;
  }

  static bool _isOkSw(Uint8List? r) {
    if (r == null || r.length < 2) return false;
    final sw1 = r[r.length - 2];
    return sw1 == 0x90 || sw1 == 0x62 || sw1 == 0x63;
  }

  static String _swHex(int sw1, int sw2) =>
      '${sw1.toRadixString(16).padLeft(2, '0')}${sw2.toRadixString(16).padLeft(2, '0')}'.toUpperCase();

  static ({int recLen, int recCount}) _parseFcpLinearRecord(Uint8List fcp) {
    for (int i = 0; i + 6 < fcp.length; i++) {
      if (fcp[i] == 0x82 && fcp[i + 1] == 0x05) {
        final recLen = (fcp[i + 4] << 8) | fcp[i + 5];
        final count = fcp[i + 6];
        return (recLen: recLen, recCount: count);
      }
    }
    return (recLen: 0, recCount: 0);
  }

  static int _parseFcpFileSize(Uint8List fcp, int fallback) {
    for (int i = 0; i + 3 < fcp.length; i++) {
      if (fcp[i] == 0x80 && fcp[i + 1] == 0x02) {
        final sz = (fcp[i + 2] << 8) | fcp[i + 3];
        if (sz > 0 && sz <= 255) return sz;
      }
    }
    return fallback;
  }

  static String _decodeBcdSwapped(Uint8List bytes) {
    final sb = StringBuffer();
    for (final b in bytes) {
      final lo = b & 0x0F;
      final hi = (b >> 4) & 0x0F;
      if (lo <= 9) sb.write(lo);
      if (hi <= 9) sb.write(hi);
    }
    return sb.toString();
  }

  static String _toHex(Uint8List b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join().toUpperCase();

  static Uint8List _fromHex(String hex) {
    final clean = hex.replaceAll(RegExp(r'[^0-9a-fA-F]'), '');
    final out = Uint8List(clean.length ~/ 2);
    for (int i = 0; i < out.length; i++) {
      out[i] = int.parse(clean.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }
}
