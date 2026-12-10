import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

class DecodedSmsPdu {
  final int rpRef;
  final String smsc;
  final String sender;
  final String text;
  final int refNum;
  final int totalParts;
  final int partSeq;

  const DecodedSmsPdu({
    required this.rpRef,
    required this.smsc,
    required this.sender,
    required this.text,
    this.refNum = 0,
    this.totalParts = 1,
    this.partSeq = 1,
  });

  bool get isMultipart => totalParts > 1;
}

class SmsPduCodec {
  SmsPduCodec._();

  static const String _gsm7Basic =
      '@£\$¥èéùìòÇ\nØø\rÅåΔ_ΦΓΛΩΠΨΣΘΞ\x1BÆæßÉ !"#¤%&\'()*+,-./0123456789:;<=>?'
      '¡ABCDEFGHIJKLMNOPQRSTUVWXYZÄÖÑÜ§¿abcdefghijklmnopqrstuvwxyzäöñüà';

  /// Parses 3GPP TS 24.011 RP-DATA (MTI = 0x01 network->MS or 0x00 MS->network) wrapping TP-DELIVER
  static DecodedSmsPdu? decodeRpData(Uint8List rp) {
    if (rp.length < 6) return null;
    final mti = rp[0];
    if (mti != 0x01 && mti != 0x00) return null;
    final rpRef = rp[1];
    int off = 2;

    // RP-Originator Address (LV)
    if (off >= rp.length) return null;
    final oaLen = rp[off++];
    String smsc = '';
    if (oaLen > 0 && off + oaLen <= rp.length) {
      smsc = _decodeAddr(rp.sublist(off + 1, off + oaLen), rp[off]);
      off += oaLen;
    }

    // RP-Destination Address (LV)
    if (off >= rp.length) return null;
    final daLen = rp[off++];
    if (off + daLen > rp.length) return null;
    off += daLen;

    // RP-User-Data (IEI 0x41 optional or direct LV)
    if (off >= rp.length) return null;
    if (rp[off] == 0x41) off++;
    if (off >= rp.length) return null;
    final tpduLen = rp[off++];
    if (off + tpduLen > rp.length) return null;
    final tpdu = rp.sublist(off, off + tpduLen);
    return _decodeTpDeliver(rpRef, smsc, Uint8List.fromList(tpdu));
  }

  static DecodedSmsPdu? _decodeTpDeliver(int rpRef, String smsc, Uint8List tp) {
    if (tp.length < 4) return null;
    int off = 0;
    final first = tp[off++];
    final hasUdhi = (first & 0x40) != 0;

    if (off >= tp.length) return null;
    final oaDigits = tp[off++];
    if (off >= tp.length) return null;
    final oaType = tp[off++];
    final oaBytes = (oaDigits + 1) ~/ 2;
    if (off + oaBytes > tp.length) return null;
    final sender = _decodeTpAddr(tp.sublist(off, off + oaBytes), oaType, oaDigits);
    off += oaBytes;

    if (off + 2 > tp.length) return null;
    // final pid = tp[off++];
    off++;
    final dcs = tp[off++];

    // SCTS (7 bytes)
    if (off + 7 >= tp.length) return null;
    off += 7;

    final udl = tp[off++];
    final ud = tp.sublist(off);

    int udhBytes = 0;
    int refNum = 0;
    int totalParts = 1;
    int partSeq = 1;

    if (hasUdhi && ud.isNotEmpty) {
      final udhl = ud[0];
      udhBytes = 1 + udhl;
      int uoff = 1;
      while (uoff + 1 < udhBytes && uoff < ud.length) {
        final iei = ud[uoff++];
        final ielen = ud[uoff++];
        if (iei == 0x00 && ielen == 3 && uoff + 3 <= ud.length) {
          refNum = ud[uoff];
          totalParts = ud[uoff + 1];
          partSeq = ud[uoff + 2];
        } else if (iei == 0x08 && ielen == 4 && uoff + 4 <= ud.length) {
          refNum = (ud[uoff] << 8) | ud[uoff + 1];
          totalParts = ud[uoff + 2];
          partSeq = ud[uoff + 3];
        }
        uoff += ielen;
      }
    }

    final alphabet = (dcs >> 2) & 0x03;
    String text;
    if (alphabet == 0x02) {
      // UCS-2 BE
      final payload = ud.length > udhBytes ? ud.sublist(udhBytes) : const <int>[];
      text = _decodeUcs2(Uint8List.fromList(payload));
    } else if (alphabet == 0x01) {
      // 8-bit
      final payload = ud.length > udhBytes ? ud.sublist(udhBytes) : const <int>[];
      text = utf8.decode(payload, allowMalformed: true);
    } else {
      // GSM-7
      final skipSeptets = udhBytes > 0 ? ((udhBytes * 8 + 6) ~/ 7) : 0;
      text = _decodeGsm7(ud, udl, skipSeptets);
    }

    return DecodedSmsPdu(
      rpRef: rpRef,
      smsc: smsc,
      sender: sender,
      text: text,
      refNum: refNum,
      totalParts: totalParts,
      partSeq: partSeq,
    );
  }

  /// Builds RP-ACK (MTI = 0x03) for inbound RP-DATA
  static Uint8List encodeRpAck(int rpRef) => Uint8List.fromList([0x03, rpRef & 0xFF]);

  /// Builds RP-DATA + TP-SUBMIT for outbound SMS (auto-selects GSM-7 or UCS-2)
  static Uint8List encodeRpSubmit({
    required int rpRef,
    required String smsc,
    required String recipient,
    required String text,
  }) {
    final tpdu = _encodeTpSubmit(recipient: recipient, text: text);
    final smscBytes = _encodeSmscAddr(smsc);
    final out = BytesBuilder();
    out.addByte(0x00); // RP-DATA MS -> Network
    out.addByte(rpRef & 0xFF);
    out.addByte(0x00); // RP-Originator Address empty
    out.addByte(smscBytes.length);
    out.add(smscBytes);
    out.addByte(tpdu.length);
    out.add(tpdu);
    return out.toBytes();
  }

  static Uint8List _encodeTpSubmit({required String recipient, required String text}) {
    final da = _encodeTpAddr(recipient);
    final isGsm7 = _canEncodeGsm7(text);
    final out = BytesBuilder();
    out.addByte(0x11); // TP-MTI=01 (SUBMIT), VPF=10
    out.addByte(0x01); // TP-MR
    out.add(da);
    out.addByte(0x00); // TP-PID
    if (isGsm7) {
      out.addByte(0x00); // DCS GSM-7
      final septets = _toGsm7Septets(text);
      out.addByte(septets.length);
      out.add(_packSeptets(septets));
    } else {
      out.addByte(0x08); // DCS UCS-2
      final ucs = _encodeUcs2(text);
      out.addByte(ucs.length);
      out.add(ucs);
    }
    out.addByte(0xA7); // TP-VP 24h
    return out.toBytes();
  }

  static String _decodeGsm7(Uint8List bytes, int totalSeptets, int skipSeptets) {
    final sb = StringBuffer();
    for (int i = skipSeptets; i < totalSeptets; i++) {
      final bitOff = i * 7;
      final byteIdx = bitOff >> 3;
      final bitIdx = bitOff & 7;
      if (byteIdx >= bytes.length) break;
      int val = (bytes[byteIdx] >> bitIdx) & 0x7F;
      if (bitIdx > 1 && byteIdx + 1 < bytes.length) {
        val |= (bytes[byteIdx + 1] << (8 - bitIdx)) & 0x7F;
      }
      if (val < _gsm7Basic.length) sb.write(_gsm7Basic[val]);
    }
    return sb.toString();
  }

  static bool _canEncodeGsm7(String text) {
    for (int i = 0; i < text.length; i++) {
      if (!_gsm7Basic.contains(text[i])) return false;
    }
    return true;
  }

  static List<int> _toGsm7Septets(String text) =>
      [for (int i = 0; i < text.length; i++) _gsm7Basic.indexOf(text[i])];

  static Uint8List _packSeptets(List<int> septets) {
    final byteCount = (septets.length * 7 + 7) ~/ 8;
    final out = Uint8List(byteCount);
    for (int i = 0; i < septets.length; i++) {
      final bitOff = i * 7;
      final b = bitOff >> 3;
      final shift = bitOff & 7;
      out[b] |= (septets[i] << shift) & 0xFF;
      if (shift > 1 && b + 1 < out.length) {
        out[b + 1] |= (septets[i] >> (8 - shift)) & 0xFF;
      }
    }
    return out;
  }

  static String _decodeUcs2(Uint8List b) {
    final units = <int>[];
    for (int i = 0; i + 1 < b.length; i += 2) {
      units.add((b[i] << 8) | b[i + 1]);
    }
    return String.fromCharCodes(units);
  }

  static Uint8List _encodeUcs2(String text) {
    final units = text.codeUnits;
    final out = Uint8List(units.length * 2);
    for (int i = 0; i < units.length; i++) {
      out[i * 2] = (units[i] >> 8) & 0xFF;
      out[i * 2 + 1] = units[i] & 0xFF;
    }
    return out;
  }

  static String _decodeAddr(List<int> bcd, int type) {
    final sb = StringBuffer();
    if ((type & 0x70) == 0x10) sb.write('+');
    for (final b in bcd) {
      final lo = b & 0x0F;
      final hi = (b >> 4) & 0x0F;
      if (lo <= 9) sb.write(lo);
      if (hi <= 9) sb.write(hi);
    }
    return sb.toString();
  }

  static String _decodeTpAddr(List<int> bytes, int type, int numDigits) {
    if ((type & 0x70) == 0x50) {
      return _decodeGsm7(Uint8List.fromList(bytes), (numDigits * 4) ~/ 7, 0);
    }
    final s = _decodeAddr(bytes, type);
    return s;
  }

  static Uint8List _encodeSmscAddr(String smsc) {
    final clean = smsc.replaceAll(RegExp(r'[^0-9+]'), '');
    if (clean.isEmpty) return Uint8List(0);
    final intl = clean.startsWith('+');
    final digits = intl ? clean.substring(1) : clean;
    return Uint8List.fromList([intl ? 0x91 : 0x81, ..._encodeBcd(digits)]);
  }

  static Uint8List _encodeTpAddr(String addr) {
    final clean = addr.replaceAll(RegExp(r'[^0-9+]'), '');
    final intl = clean.startsWith('+');
    final digits = intl ? clean.substring(1) : clean;
    return Uint8List.fromList([digits.length, intl ? 0x91 : 0x81, ..._encodeBcd(digits)]);
  }

  static List<int> _encodeBcd(String digits) {
    final out = <int>[];
    for (int i = 0; i < digits.length; i += 2) {
      final d1 = int.parse(digits[i]);
      final d2 = (i + 1 < digits.length) ? int.parse(digits[i + 1]) : 0x0F;
      out.add((d2 << 4) | d1);
    }
    return out;
  }
}

/// Concatenated long SMS reassembly bucket with timeout flush
class SmsConcatReassembler {
  final Duration timeout;
  final void Function(DecodedSmsPdu assembled) onComplete;

  final Map<String, _Bucket> _buckets = {};

  SmsConcatReassembler({
    this.timeout = const Duration(seconds: 6),
    required this.onComplete,
  });

  void addPart(DecodedSmsPdu pdu) {
    if (!pdu.isMultipart) {
      onComplete(pdu);
      return;
    }
    final key = '${pdu.sender}|${pdu.refNum}|${pdu.totalParts}';
    final bucket = _buckets.putIfAbsent(
      key,
      () => _Bucket(
        first: pdu,
        timer: Timer(timeout, () => _flush(key)),
      ),
    );
    bucket.parts[pdu.partSeq] = pdu.text;
    if (bucket.parts.length >= pdu.totalParts) {
      bucket.timer.cancel();
      _flush(key);
    }
  }

  void _flush(String key) {
    final b = _buckets.remove(key);
    if (b == null) return;
    final sb = StringBuffer();
    for (int i = 1; i <= b.first.totalParts; i++) {
      sb.write(b.parts[i] ?? '');
    }
    onComplete(DecodedSmsPdu(
      rpRef: b.first.rpRef,
      smsc: b.first.smsc,
      sender: b.first.sender,
      text: sb.toString(),
      refNum: b.first.refNum,
      totalParts: 1,
      partSeq: 1,
    ));
  }

  void dispose() {
    for (final b in _buckets.values) {
      b.timer.cancel();
    }
    _buckets.clear();
  }
}

class _Bucket {
  final DecodedSmsPdu first;
  final Timer timer;
  final Map<int, String> parts = {};
  _Bucket({required this.first, required this.timer});
}
