import 'dart:ffi';
import 'dart:typed_data';

import '../core/models.dart';
import '../core/session_logger.dart';
import '../native/simer_ffi.dart';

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

  static String? _lastUsimAidHex;
  static int _lastChannel = 0;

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

  static Future<SimCardInfo?> readCard(String readerName, {String atr = ''}) async {
    final ffi = SimerFfi.instance;
    final h = ffi.openReader(readerName);
    if (h == nullptr) return null;
    int ch = 0;
    try {
      final realAtr = atr.isNotEmpty ? atr : ffi.getAtr(h);
      final iccid = _readIccid(ffi, h);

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
      final mnc = (imsi.length >= 3 + mncLen) ? imsi.substring(3, 3 + mncLen) : (imsi.length >= 5 ? imsi.substring(3, 5) : '');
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

  static UsimAuthResult? authenticate(String readerName, Uint8List rand16, Uint8List autn16) {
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
        final res = Uint8List.fromList(body.sublist(off, off + resLen));
        off += resLen;
        final ckLen = body[off++];
        final ck = Uint8List.fromList(body.sublist(off, off + ckLen));
        off += ckLen;
        final ikLen = body[off++];
        final ik = Uint8List.fromList(body.sublist(off, off + ikLen));
        return UsimAuthResult(success: true, res: res, ck: ck, ik: ik, auts: Uint8List(0));
      }
      if (body[0] == 0xDC && body.length > 2) {
        final autsLen = body[1];
        final auts = Uint8List.fromList(body.sublist(2, 2 + autsLen));
        return UsimAuthResult(success: false, resync: true, res: Uint8List(0), ck: Uint8List(0), ik: Uint8List(0), auts: auts);
      }
      return null;
    } finally {
      if (ch > 0) ffi.closeChannel(h, ch);
      ffi.closeReader(h);
    }
  }

  static ({String aid, int channel})? _discoverAndSelectUsim(SimerFfi ffi, Pointer<Void> h) {
    // 1. Try EF_DIR (3F00 -> 2F00) with FCP record length parsing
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

    // 2. Fallback: partial AID + common full USIM AIDs across P2=0x04 / 0x00 / 0x0C
    SessionLogger.append('VoWiFi', 'EF_DIR：没读到 USIM AID，按部分 AID / 换 P2 再试');
    const candidates = [
      'A0000000871002',
      'A0000000871002FFFFFFFF89',
      'A0000000871002FF33FF018900000100',
      'A0000000871002FF86FF0389',
      'A0000000871002FF49FF0189',
    ];
    for (final aid in candidates) {
      if (_selectAid(ffi, h, aid, 0)) {
        return (aid: aid, channel: 0);
      }
    }

    // 3. Logical channel fallback (some eUICC profiles reject basic channel SELECT)
    for (final aid in candidates) {
      final ch = ffi.openChannel(h, aid);
      if (ch > 0) {
        return (aid: aid, channel: ch);
      }
    }
    return null;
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
      // Trim trailing FFs if malformed TLV length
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

  static bool _selectAid(SimerFfi ffi, Pointer<Void> h, String aidHex, int ch) {
    final cla = _claHex(ch);
    final len = (aidHex.length ~/ 2).toRadixString(16).padLeft(2, '0').toUpperCase();
    for (final p2 in const ['04', '00', '0C']) {
      for (final le in const ['00', '']) {
        final r = _tx(ffi, h, '${cla}A4${p2}04'.replaceRange(4, 6, p2) + '$len$aidHex$le');
        if (_isOkSw(r)) return true;
      }
    }
    return false;
  }

  static ({bool ok, Uint8List fcp, String sw}) _selectFile(SimerFfi ffi, Pointer<Void> h, String fidHex, {int ch = 0}) {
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

  static bool _isOkSw(Uint8List? r) {
    if (r == null || r.length < 2) return false;
    final sw1 = r[r.length - 2];
    return sw1 == 0x90 || sw1 == 0x62 || sw1 == 0x63;
  }

  static String _swHex(int sw1, int sw2) =>
      '${sw1.toRadixString(16).padLeft(2, '0')}${sw2.toRadixString(16).padLeft(2, '0')}'.toUpperCase();

  static ({int recLen, int recCount}) _parseFcpLinearRecord(Uint8List fcp) {
    // Look for tag 0x82 len 0x05 (file descriptor for linear fixed): 82 05 42 21 <hi> <lo> <count>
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

  static Uint8List? _readBinary(SimerFfi ffi, Pointer<Void> h, String fidHex, int fallbackLen, {int ch = 0}) {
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
    final le = (recLen > 0 && recLen <= 255) ? recLen.toRadixString(16).padLeft(2, '0').toUpperCase() : '20';
    final cla = _claHex(ch);
    var r = _tx(ffi, h, '${cla}B20104$le');
    if (r == null || !_isOkSw(r)) r = _tx(ffi, h, '${cla}B2010400');
    if (r == null || r.length < 16 || !_isOkSw(r)) return '';
    final rec = r.sublist(0, r.length - 2);
    final numStart = rec.length - 14;
    if (numStart < 0) return '';
    final bcdLen = rec[numStart];
    if (bcdLen < 2 || bcdLen > 11) return '';
    final tonNpi = rec[numStart + 1];
    final digits = _decodeBcdSwapped(Uint8List.fromList(rec.sublist(numStart + 2, numStart + 1 + bcdLen)));
    return (tonNpi == 0x91 && !digits.startsWith('+')) ? '+$digits' : digits;
  }

  static String _readSmsc(SimerFfi ffi, Pointer<Void> h, int ch) {
    final sel = _selectFile(ffi, h, '6F42', ch: ch);
    if (!sel.ok) return '';
    final recLen = _parseFcpLinearRecord(sel.fcp).recLen;
    final le = (recLen > 0 && recLen <= 255) ? recLen.toRadixString(16).padLeft(2, '0').toUpperCase() : '28';
    final cla = _claHex(ch);
    var r = _tx(ffi, h, '${cla}B20104$le');
    if (r == null || !_isOkSw(r)) r = _tx(ffi, h, '${cla}B2010400');
    if (r == null || r.length < 28 || !_isOkSw(r)) return '';
    final rec = r.sublist(0, r.length - 2);
    final scaOff = rec.length - 15;
    if (scaOff < 0) return '';
    final scaLen = rec[scaOff];
    if (scaLen < 2 || scaLen > 11 || scaOff + 1 + scaLen > rec.length) return '';
    final tonNpi = rec[scaOff + 1];
    final digits = _decodeBcdSwapped(Uint8List.fromList(rec.sublist(scaOff + 2, scaOff + 1 + scaLen)));
    return (tonNpi == 0x91 && !digits.startsWith('+')) ? '+$digits' : digits;
  }

  static Uint8List? _tx(SimerFfi ffi, Pointer<Void> h, String apduHex) {
    final hex = ffi.transmitHex(h, apduHex);
    if (hex == null || hex.isEmpty) return null;
    return _fromHex(hex);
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
