import 'dart:io';
import 'dart:typed_data';

import '../core/session_logger.dart';
import '../native/simer_ffi.dart';
import 'ikev2_engine.dart';

class GmIpsecConfig {
  final String ealg; // 'aes-cbc' | 'null'
  final String alg; // 'hmac-sha-1-96' | 'hmac-md5-96'
  final Uint8List ck; // 16B
  final Uint8List ik; // 16B
  final int uePortC;
  final int uePortS;
  final int ueSpiC;
  final int ueSpiS;
  final int srvPortC;
  final int srvPortS;
  final int srvSpiC;
  final int srvSpiS;

  const GmIpsecConfig({
    required this.ealg,
    required this.alg,
    required this.ck,
    required this.ik,
    required this.uePortC,
    required this.uePortS,
    required this.ueSpiC,
    required this.ueSpiS,
    required this.srvPortC,
    required this.srvPortS,
    required this.srvSpiC,
    required this.srvSpiS,
  });

  int get cngAlgId => alg.contains('md5') ? 1 : 2; // 1=MD5, 2=SHA1
  bool get isNullEnc => ealg == 'null';
}

/// User-space IPsec ESP + Gm IPsec (3GPP TS 33.203) + IPv4/IPv6 fragmentation + UDP/Passive TCP stack
class VirtualNet {
  final IkeTunnelKeys keys;
  final Future<void> Function(Uint8List espPacket) onSendEsp;

  int _espSeqOut = 1;
  int _gmSeqOut = 1;
  int _ipId = 1;
  GmIpsecConfig? _gm;
  final Map<int, _Ipv6FragBuf> _v6Frags = {};
  final Map<String, _TcpConn> _tcpConns = {};

  void Function(int srcPort, int dstPort, Uint8List payload)? onUdpPacket;
  void Function(int srcPort, int dstPort, Uint8List payload)? onTcpPayload;
  void Function(String connKey, Uint8List payload)? onTcpMessage;

  VirtualNet({required this.keys, required this.onSendEsp});

  bool get isIpv6 => keys.innerIp.contains(':');
  bool get hasGmIpsec => _gm != null;

  void enableGmIpsec(GmIpsecConfig cfg) {
    _gm = cfg;
    _gmSeqOut = 1;
    SessionLogger.append('VoWiFi', 'Gm IPsec 就绪：ealg=${cfg.ealg} alg=${cfg.alg} port-s=${cfg.srvPortS}');
  }

  void disableGmIpsec() {
    _gm = null;
  }

  /// Wraps an inner UDP datagram into optional Gm Transport ESP -> IP(v4/v6) -> optional MTU fragmentation -> Tunnel ESP
  Future<void> sendUdp({
    required int srcPort,
    required String dstIp,
    required int dstPort,
    required Uint8List payload,
    int maxMtu = 1280,
    bool useGmIpsec = false,
  }) async {
    final isV6 = dstIp.contains(':');
    final udp = _buildUdpPacket(
      srcIp: keys.innerIp,
      dstIp: dstIp,
      srcPort: srcPort,
      dstPort: dstPort,
      payload: payload,
      isV6: isV6,
    );

    int innerProto = 17;
    Uint8List innerL4 = udp;
    if (useGmIpsec && _gm != null) {
      final spi = dstPort == _gm!.srvPortS ? _gm!.srvSpiS : _gm!.srvSpiC;
      innerL4 = wrapGmEsp(udp, 17, spi, _gmSeqOut++);
      innerProto = 50;
    }

    await _sendInnerIp(dstIp, innerProto, innerL4, maxMtu: maxMtu, isV6: isV6);
  }

  Future<void> sendTcpData(String connKey, Uint8List data, {int maxMtu = 1280}) async {
    final conn = _tcpConns[connKey];
    if (conn == null || data.isEmpty) return;
    final seg = _buildTcpSegment(
      srcIp: keys.innerIp,
      dstIp: conn.remoteIp,
      srcPort: conn.localPort,
      dstPort: conn.remotePort,
      seq: conn.seqOut,
      ack: conn.ackIn,
      flags: 0x18, // PSH | ACK
      payload: data,
      isV6: conn.remoteIp.contains(':'),
    );
    conn.seqOut = (conn.seqOut + data.length) & 0xFFFFFFFF;
    await _sendTcpSegment(conn, seg, maxMtu: maxMtu);
  }

  Future<void> _sendTcpSegment(_TcpConn conn, Uint8List seg, {int maxMtu = 1280}) async {
    final isV6 = conn.remoteIp.contains(':');
    int innerProto = 6;
    Uint8List innerL4 = seg;
    if (conn.viaGmIpsec && _gm != null) {
      final spi = conn.remotePort == _gm!.srvPortS ? _gm!.srvSpiS : _gm!.srvSpiC;
      innerL4 = wrapGmEsp(seg, 6, spi, _gmSeqOut++);
      innerProto = 50;
    }
    await _sendInnerIp(conn.remoteIp, innerProto, innerL4, maxMtu: maxMtu, isV6: isV6);
  }

  Future<void> _sendInnerIp(
    String dstIp,
    int proto,
    Uint8List l4Payload, {
    required int maxMtu,
    required bool isV6,
  }) async {
    if (isV6) {
      final fragments = _fragmentIpv6(keys.innerIp, dstIp, proto, l4Payload, maxMtu);
      if (fragments.length > 1) {
        SessionLogger.append('VoWiFi', '内层 ${l4Payload.length + 40}B 切成 ${fragments.length} 片');
      }
      for (final frag in fragments) {
        final esp = wrapEsp(frag, 41); // IPv6 next header
        await onSendEsp(esp);
      }
    } else {
      final ip4 = _buildIpv4Packet(keys.innerIp, dstIp, proto, l4Payload);
      final esp = wrapEsp(ip4, 4); // IPv4 next header
      await onSendEsp(esp);
    }
  }

  void handleIncomingEsp(Uint8List esp) {
    final inner = unwrapEsp(esp);
    if (inner == null || inner.payload.length < 20) return;
    final ver = (inner.payload[0] >> 4) & 0x0F;
    if (ver == 6 && inner.payload.length >= 40) {
      final nextHdr = inner.payload[6];
      final srcIp = InternetAddress.fromRawAddress(Uint8List.fromList(inner.payload.sublist(8, 24))).address;
      final l4 = Uint8List.fromList(inner.payload.sublist(40));
      if (nextHdr == 44 && l4.length >= 8) {
        _handleIpv6Fragment(l4, srcIp);
      } else {
        _dispatchL4(nextHdr, l4, srcIp);
      }
    } else if (ver == 4 && inner.payload.length >= 20) {
      final ihl = (inner.payload[0] & 0x0F) * 4;
      final proto = inner.payload[9];
      final srcIp = inner.payload.sublist(12, 16).join('.');
      final l4 = Uint8List.fromList(inner.payload.sublist(ihl));
      _dispatchL4(proto, l4, srcIp);
    }
  }

  void _handleIpv6Fragment(Uint8List fragPayload, String srcIp) {
    final upperHdr = fragPayload[0];
    final offFlags = (fragPayload[2] << 8) | fragPayload[3];
    final fragOff = (offFlags >> 3) * 8;
    final more = (offFlags & 0x01) != 0;
    final fragId = (fragPayload[4] << 24) | (fragPayload[5] << 16) | (fragPayload[6] << 8) | fragPayload[7];
    final chunk = fragPayload.sublist(8);

    final buf = _v6Frags.putIfAbsent(fragId, () => _Ipv6FragBuf(upperHdr, srcIp));
    buf.parts[fragOff] = chunk;
    if (!more) buf.totalLen = fragOff + chunk.length;

    if (buf.totalLen != null) {
      final assembled = Uint8List(buf.totalLen!);
      int covered = 0;
      final sorted = buf.parts.keys.toList()..sort();
      for (final off in sorted) {
        if (off != covered) return;
        final part = buf.parts[off]!;
        if (off + part.length > assembled.length) return;
        assembled.setRange(off, off + part.length, part);
        covered += part.length;
      }
      if (covered == buf.totalLen) {
        _v6Frags.remove(fragId);
        _dispatchL4(buf.nextHdr, assembled, buf.srcIp);
      }
    }
  }

  void _dispatchL4(int proto, Uint8List l4, String srcIp, {bool viaGmIpsec = false}) {
    if (proto == 50 && _gm != null && !viaGmIpsec) {
      final unwrapped = unwrapGmEsp(l4);
      if (unwrapped != null) {
        _dispatchL4(unwrapped.nextHeader, unwrapped.payload, srcIp, viaGmIpsec: true);
      }
      return;
    }

    if (proto == 17 && l4.length >= 8) {
      final srcPort = (l4[0] << 8) | l4[1];
      final dstPort = (l4[2] << 8) | l4[3];
      onUdpPacket?.call(srcPort, dstPort, Uint8List.fromList(l4.sublist(8)));
    } else if (proto == 6 && l4.length >= 20) {
      _handleIncomingTcp(l4, srcIp, viaGmIpsec: viaGmIpsec);
    }
  }

  void _handleIncomingTcp(Uint8List seg, String srcIp, {required bool viaGmIpsec}) {
    final remotePort = (seg[0] << 8) | seg[1];
    final localPort = (seg[2] << 8) | seg[3];
    final seq = ByteData.sublistView(seg, 4, 8).getUint32(0);
    final dataOff = ((seg[12] >> 4) & 0x0F) * 4;
    final flags = seg[13];
    if (dataOff < 20 || dataOff > seg.length) return;
    final payload = Uint8List.fromList(seg.sublist(dataOff));
    final key = '$srcIp:$remotePort->$localPort';
    final isV6 = srcIp.contains(':');

    if ((flags & 0x02) != 0) {
      // SYN -> passive open
      final conn = _TcpConn(
        remoteIp: srcIp,
        remotePort: remotePort,
        localPort: localPort,
        seqOut: 0x10000001,
        ackIn: (seq + 1) & 0xFFFFFFFF,
        viaGmIpsec: viaGmIpsec,
      );
      _tcpConns[key] = conn;
      SessionLogger.append('VoWiFi', 'TCP 被动打开 :$localPort ⇄ $srcIp:$remotePort');
      final synAck = _buildTcpSegment(
        srcIp: keys.innerIp,
        dstIp: srcIp,
        srcPort: localPort,
        dstPort: remotePort,
        seq: conn.seqOut,
        ack: conn.ackIn,
        flags: 0x12, // SYN | ACK
        options: const [0x02, 0x04, 0x04, 0xB0], // MSS 1200
        isV6: isV6,
      );
      conn.seqOut = (conn.seqOut + 1) & 0xFFFFFFFF;
      _sendTcpSegment(conn, synAck);
      return;
    }

    final conn = _tcpConns[key];
    if (conn == null) {
      if (payload.isNotEmpty) {
        onTcpPayload?.call(remotePort, localPort, payload);
      }
      return;
    }

    if (payload.isNotEmpty && seq == conn.ackIn) {
      conn.ackIn = (conn.ackIn + payload.length) & 0xFFFFFFFF;
      final ackSeg = _buildTcpSegment(
        srcIp: keys.innerIp,
        dstIp: srcIp,
        srcPort: localPort,
        dstPort: remotePort,
        seq: conn.seqOut,
        ack: conn.ackIn,
        flags: 0x10, // ACK
        isV6: isV6,
      );
      _sendTcpSegment(conn, ackSeg);
      onTcpMessage?.call(key, payload);
      onTcpPayload?.call(remotePort, localPort, payload);
    }

    if ((flags & 0x01) != 0) {
      // FIN
      conn.ackIn = (conn.ackIn + 1) & 0xFFFFFFFF;
      final finAck = _buildTcpSegment(
        srcIp: keys.innerIp,
        dstIp: srcIp,
        srcPort: localPort,
        dstPort: remotePort,
        seq: conn.seqOut,
        ack: conn.ackIn,
        flags: 0x11, // FIN | ACK
        isV6: isV6,
      );
      _sendTcpSegment(conn, finAck);
      _tcpConns.remove(key);
    }
  }

  /// Wrap L4 packet in 3GPP TS 33.203 Gm Transport-Mode ESP
  Uint8List wrapGmEsp(Uint8List l4Packet, int nextHeader, int spi, int seq) {
    final cfg = _gm!;
    final ffi = SimerFfi.instance;
    final algId = cfg.cngAlgId;

    if (cfg.isNullEnc) {
      final rem = (l4Packet.length + 2) % 4;
      final padLen = (4 - rem) % 4;
      final padded = Uint8List(l4Packet.length + padLen + 2);
      padded.setAll(0, l4Packet);
      for (int i = 0; i < padLen; i++) {
        padded[l4Packet.length + i] = i + 1;
      }
      padded[padded.length - 2] = padLen;
      padded[padded.length - 1] = nextHeader;

      final hdr = ByteData(8)
        ..setUint32(0, spi)
        ..setUint32(4, seq);
      final authData = Uint8List.fromList([...hdr.buffer.asUint8List(), ...padded]);
      final mac = ffi.hmac(algId, cfg.ik, authData);
      return Uint8List.fromList([...authData, ...mac.sublist(0, 12)]);
    } else {
      final iv = ffi.randomBytes(16);
      final rem = (l4Packet.length + 2) % 16;
      final padLen = (16 - rem) % 16;
      final padded = Uint8List(l4Packet.length + padLen + 2);
      padded.setAll(0, l4Packet);
      for (int i = 0; i < padLen; i++) {
        padded[l4Packet.length + i] = i + 1;
      }
      padded[padded.length - 2] = padLen;
      padded[padded.length - 1] = nextHeader;

      final ct = ffi.aesCbc(encrypt: true, key: cfg.ck, iv16: iv, input: padded);
      final hdr = ByteData(8)
        ..setUint32(0, spi)
        ..setUint32(4, seq);
      final authData = Uint8List.fromList([...hdr.buffer.asUint8List(), ...iv, ...ct]);
      final mac = ffi.hmac(algId, cfg.ik, authData);
      return Uint8List.fromList([...authData, ...mac.sublist(0, 12)]);
    }
  }

  /// Unwrap 3GPP TS 33.203 Gm Transport-Mode ESP
  ({int nextHeader, Uint8List payload})? unwrapGmEsp(Uint8List esp) {
    final cfg = _gm;
    if (cfg == null) return null;
    final minLen = cfg.isNullEnc ? (8 + 4 + 12) : (8 + 16 + 16 + 12);
    if (esp.length < minLen) return null;

    final spi = ByteData.sublistView(esp, 0, 4).getUint32(0);
    if (spi != cfg.ueSpiC && spi != cfg.ueSpiS) return null;

    final ffi = SimerFfi.instance;
    final authData = Uint8List.fromList(esp.sublist(0, esp.length - 12));
    final mac = ffi.hmac(cfg.cngAlgId, cfg.ik, authData);
    for (int i = 0; i < 12; i++) {
      if (mac[i] != esp[esp.length - 12 + i]) return null;
    }

    late Uint8List plain;
    if (cfg.isNullEnc) {
      plain = Uint8List.fromList(esp.sublist(8, esp.length - 12));
    } else {
      final iv = Uint8List.fromList(esp.sublist(8, 24));
      final ct = Uint8List.fromList(esp.sublist(24, esp.length - 12));
      if (ct.isEmpty || ct.length % 16 != 0) return null;
      plain = ffi.aesCbc(encrypt: false, key: cfg.ck, iv16: iv, input: ct);
    }

    if (plain.length < 2) return null;
    final padLen = plain[plain.length - 2];
    final nextHdr = plain[plain.length - 1];
    final end = plain.length - 2 - padLen;
    if (end < 0) return null;
    return (nextHeader: nextHdr, payload: Uint8List.fromList(plain.sublist(0, end)));
  }

  Uint8List wrapEsp(Uint8List innerIpPacket, int nextHeader) {
    final ffi = SimerFfi.instance;
    final iv = ffi.randomBytes(16);
    final rem = (innerIpPacket.length + 2) % 16;
    final padLen = (16 - rem) % 16;
    final padded = Uint8List(innerIpPacket.length + padLen + 2);
    padded.setAll(0, innerIpPacket);
    for (int i = 0; i < padLen; i++) {
      padded[innerIpPacket.length + i] = i + 1;
    }
    padded[padded.length - 2] = padLen;
    padded[padded.length - 1] = nextHeader;

    final ct = ffi.aesCbc(encrypt: true, key: keys.encKeyOut, iv16: iv, input: padded);
    final hdr = ByteData(8);
    hdr.setUint32(0, keys.espSpiOut);
    hdr.setUint32(4, _espSeqOut++);

    final authData = Uint8List.fromList([...hdr.buffer.asUint8List(), ...iv, ...ct]);
    final algId = keys.childIntegAlgId;
    final icvLen = keys.childIcvLen;
    final mac = ffi.hmac(algId, keys.intKeyOut, authData);
    return Uint8List.fromList([...authData, ...mac.sublist(0, icvLen)]);
  }

  ({int nextHeader, Uint8List payload})? unwrapEsp(Uint8List esp) {
    final algId = keys.childIntegAlgId;
    final icvLen = keys.childIcvLen;
    if (esp.length < 8 + 16 + 16 + icvLen) return null;
    final ffi = SimerFfi.instance;
    final authData = Uint8List.fromList(esp.sublist(0, esp.length - icvLen));
    final mac = ffi.hmac(algId, keys.intKeyIn, authData);
    for (int i = 0; i < icvLen; i++) {
      if (mac[i] != esp[esp.length - icvLen + i]) return null;
    }
    final iv = Uint8List.fromList(esp.sublist(8, 24));
    final ct = Uint8List.fromList(esp.sublist(24, esp.length - icvLen));
    if (ct.isEmpty || ct.length % 16 != 0) return null;
    final plain = ffi.aesCbc(encrypt: false, key: keys.encKeyIn, iv16: iv, input: ct);
    if (plain.length < 2) return null;
    final padLen = plain[plain.length - 2];
    final nextHdr = plain[plain.length - 1];
    final end = plain.length - 2 - padLen;
    if (end < 0) return null;
    return (nextHeader: nextHdr, payload: Uint8List.fromList(plain.sublist(0, end)));
  }

  List<Uint8List> _fragmentIpv6(String srcIp, String dstIp, int nextHdr, Uint8List payload, int mtu) {
    final src = _parseIpv6(srcIp);
    final dst = _parseIpv6(dstIp);
    if (40 + payload.length <= mtu) {
      final hdr = Uint8List(40);
      hdr[0] = 0x60;
      hdr[4] = (payload.length >> 8) & 0xFF;
      hdr[5] = payload.length & 0xFF;
      hdr[6] = nextHdr;
      hdr[7] = 64;
      hdr.setRange(8, 24, src);
      hdr.setRange(24, 40, dst);
      return [Uint8List.fromList([...hdr, ...payload])];
    }

    final maxFragPayload = ((mtu - 48) ~/ 8) * 8;
    final fragId = _ipId++;
    final out = <Uint8List>[];
    for (int off = 0; off < payload.length; off += maxFragPayload) {
      final end = (off + maxFragPayload < payload.length) ? off + maxFragPayload : payload.length;
      final more = end < payload.length ? 1 : 0;
      final chunk = payload.sublist(off, end);
      final totalLen = 8 + chunk.length;

      final hdr = Uint8List(48);
      hdr[0] = 0x60;
      hdr[4] = (totalLen >> 8) & 0xFF;
      hdr[5] = totalLen & 0xFF;
      hdr[6] = 44; // Fragment Header
      hdr[7] = 64;
      hdr.setRange(8, 24, src);
      hdr.setRange(24, 40, dst);

      hdr[40] = nextHdr;
      final offFlags = ((off ~/ 8) << 3) | more;
      hdr[42] = (offFlags >> 8) & 0xFF;
      hdr[43] = offFlags & 0xFF;
      hdr[44] = (fragId >> 24) & 0xFF;
      hdr[45] = (fragId >> 16) & 0xFF;
      hdr[46] = (fragId >> 8) & 0xFF;
      hdr[47] = fragId & 0xFF;

      out.add(Uint8List.fromList([...hdr, ...chunk]));
    }
    return out;
  }

  Uint8List _buildIpv4Packet(String srcIp, String dstIp, int proto, Uint8List payload) {
    final total = 20 + payload.length;
    final hdr = Uint8List(20);
    hdr[0] = 0x45;
    hdr[2] = (total >> 8) & 0xFF;
    hdr[3] = total & 0xFF;
    final id = _ipId++;
    hdr[4] = (id >> 8) & 0xFF;
    hdr[5] = id & 0xFF;
    hdr[8] = 64;
    hdr[9] = proto;
    hdr.setRange(12, 16, _parseIpv4(srcIp));
    hdr.setRange(16, 20, _parseIpv4(dstIp));
    final csum = _checksum(hdr);
    hdr[10] = (csum >> 8) & 0xFF;
    hdr[11] = csum & 0xFF;
    return Uint8List.fromList([...hdr, ...payload]);
  }

  Uint8List _buildUdpPacket({
    required String srcIp,
    required String dstIp,
    required int srcPort,
    required int dstPort,
    required Uint8List payload,
    required bool isV6,
  }) {
    final len = 8 + payload.length;
    final udp = Uint8List(len);
    udp[0] = (srcPort >> 8) & 0xFF;
    udp[1] = srcPort & 0xFF;
    udp[2] = (dstPort >> 8) & 0xFF;
    udp[3] = dstPort & 0xFF;
    udp[4] = (len >> 8) & 0xFF;
    udp[5] = len & 0xFF;
    udp.setRange(8, len, payload);

    if (isV6) {
      final pseudo = BytesBuilder()
        ..add(_parseIpv6(srcIp))
        ..add(_parseIpv6(dstIp))
        ..add([(len >> 24) & 0xFF, (len >> 16) & 0xFF, (len >> 8) & 0xFF, len & 0xFF])
        ..add([0, 0, 0, 17])
        ..add(udp);
      var c = _checksum(pseudo.toBytes());
      if (c == 0) c = 0xFFFF;
      udp[6] = (c >> 8) & 0xFF;
      udp[7] = c & 0xFF;
    }
    return udp;
  }

  Uint8List _buildTcpSegment({
    required String srcIp,
    required String dstIp,
    required int srcPort,
    required int dstPort,
    required int seq,
    required int ack,
    required int flags,
    List<int> options = const [],
    Uint8List? payload,
    required bool isV6,
  }) {
    final hdrLen = 20 + options.length;
    final dataLen = payload?.length ?? 0;
    final seg = Uint8List(hdrLen + dataLen);
    final bd = ByteData.sublistView(seg);
    bd.setUint16(0, srcPort);
    bd.setUint16(2, dstPort);
    bd.setUint32(4, seq);
    bd.setUint32(8, ack);
    seg[12] = ((hdrLen ~/ 4) << 4) & 0xF0;
    seg[13] = flags;
    bd.setUint16(14, 65535); // Window
    if (options.isNotEmpty) seg.setRange(20, hdrLen, options);
    if (payload != null && payload.isNotEmpty) seg.setRange(hdrLen, hdrLen + dataLen, payload);

    final pseudo = BytesBuilder();
    if (isV6) {
      pseudo
        ..add(_parseIpv6(srcIp))
        ..add(_parseIpv6(dstIp))
        ..add([(seg.length >> 24) & 0xFF, (seg.length >> 16) & 0xFF, (seg.length >> 8) & 0xFF, seg.length & 0xFF])
        ..add([0, 0, 0, 6]);
    } else {
      pseudo
        ..add(_parseIpv4(srcIp))
        ..add(_parseIpv4(dstIp))
        ..add([0, 6, (seg.length >> 8) & 0xFF, seg.length & 0xFF]);
    }
    pseudo.add(seg);
    final c = _checksum(pseudo.toBytes());
    seg[16] = (c >> 8) & 0xFF;
    seg[17] = c & 0xFF;
    return seg;
  }

  static int _checksum(Uint8List data) {
    int sum = 0;
    for (int i = 0; i + 1 < data.length; i += 2) {
      sum += (data[i] << 8) | data[i + 1];
    }
    if (data.length.isOdd) sum += (data.last << 8);
    while ((sum >> 16) != 0) {
      sum = (sum & 0xFFFF) + (sum >> 16);
    }
    return (~sum) & 0xFFFF;
  }

  static Uint8List _parseIpv4(String ip) =>
      Uint8List.fromList(ip.split('.').map((p) => int.tryParse(p) ?? 0).toList());

  static Uint8List _parseIpv6(String ip) {
    final parsed = InternetAddress.tryParse(ip);
    if (parsed != null && parsed.type == InternetAddressType.IPv6) {
      return parsed.rawAddress;
    }
    return Uint8List(16);
  }
}

class _Ipv6FragBuf {
  final int nextHdr;
  final String srcIp;
  final Map<int, Uint8List> parts = {};
  int? totalLen;
  _Ipv6FragBuf(this.nextHdr, this.srcIp);
}

class _TcpConn {
  final String remoteIp;
  final int remotePort;
  final int localPort;
  int seqOut;
  int ackIn;
  final bool viaGmIpsec;

  _TcpConn({
    required this.remoteIp,
    required this.remotePort,
    required this.localPort,
    required this.seqOut,
    required this.ackIn,
    required this.viaGmIpsec,
  });
}
