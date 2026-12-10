import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../core/models.dart';
import '../core/session_logger.dart';
import '../native/simer_ffi.dart';
import '../services/dial_guard.dart';
import 'ikev2_engine.dart';
import 'rtp_voice.dart';
import 'sms_pdu.dart';
import 'usim_reader.dart';
import 'virtual_net.dart';

class SipEngine {
  final SimCardInfo card;
  final CarrierPreset preset;
  final IkeTunnelKeys tunnel;
  final VirtualNet net;

  final void Function(DecodedSmsPdu sms)? onSmsReceived;
  final void Function(String caller)? onIncomingCall;
  final void Function(String state)? onCallStateChanged;

  late final RtpVoiceEngine rtp;
  late final SmsConcatReassembler _reassembler;

  int _cseq = 1;
  final int _rtpPort = 41118;
  late final int _uePortC;
  late final int _uePortS;
  late final int _ueSpiC;
  late final int _ueSpiS;
  late final String _imeiFmt;
  late final bool _useIpsec;

  String _pcscfIp = '';
  int _srvPortS = 5060;
  String _secServerRaw = '';
  String _impu = '';
  String _msisdn = '';
  String _serviceRoute = '';
  int _regExpires = 3600;
  String _activeCallId = '';
  String _activeRemoteUri = '';
  String _remoteRtpIp = '';
  int _remoteRtpPort = 0;

  Completer<String>? _pendingResp;
  Timer? _reRegTimer;

  SipEngine({
    required this.card,
    required this.preset,
    required this.tunnel,
    required this.net,
    this.onSmsReceived,
    this.onIncomingCall,
    this.onCallStateChanged,
  }) {
    final ffi = SimerFfi.instance;
    final rnd = ffi.randomBytes(12);
    final bd = ByteData.sublistView(rnd);
    _uePortC = 25000 + (bd.getUint16(0) % 18000);
    _uePortS = _uePortC + 1000 + (bd.getUint16(2) % 500);
    _ueSpiC = 0x10000 + (bd.getUint32(4) & 0x7FFEFFFF);
    _ueSpiS = 0x10000 + (bd.getUint32(8) & 0x7FFEFFFF);
    _imeiFmt = '86292606-050656-0';
    _useIpsec = preset.raw['useIPsec'] != false;

    _pcscfIp = tunnel.pcscfIps.isNotEmpty ? tunnel.pcscfIps.first : '';
    _impu = 'sip:${card.imsi}@${preset.imsDomain}';
    rtp = RtpVoiceEngine(
      localPort: _rtpPort,
      onSendRtp: (pkt) async {
        if (_remoteRtpIp.isNotEmpty && _remoteRtpPort > 0) {
          await net.sendUdp(srcPort: _rtpPort, dstIp: _remoteRtpIp, dstPort: _remoteRtpPort, payload: pkt);
        }
      },
    );
    _reassembler = SmsConcatReassembler(
      onComplete: (assembled) => onSmsReceived?.call(assembled),
    );
    net.onUdpPacket = _handleUdp;
    net.onTcpMessage = (connKey, payload) => _handleSipBytes(payload, tcpConnKey: connKey);
  }

  String get impu => _impu;
  String get msisdn => _msisdn;

  String _securityClientHeader() {
    return 'ipsec-3gpp; alg=hmac-sha-1-96; ealg=aes-cbc; prot=esp; mod=trans; spi-c=$_ueSpiC; spi-s=$_ueSpiS; port-c=$_uePortC; port-s=$_uePortS, '
        'ipsec-3gpp; alg=hmac-sha-1-96; ealg=null; prot=esp; mod=trans; spi-c=$_ueSpiC; spi-s=$_ueSpiS; port-c=$_uePortC; port-s=$_uePortS, '
        'ipsec-3gpp; alg=hmac-md5-96; ealg=aes-cbc; prot=esp; mod=trans; spi-c=$_ueSpiC; spi-s=$_ueSpiS; port-c=$_uePortC; port-s=$_uePortS, '
        'ipsec-3gpp; alg=hmac-md5-96; ealg=null; prot=esp; mod=trans; spi-c=$_ueSpiC; spi-s=$_ueSpiS; port-c=$_uePortC; port-s=$_uePortS';
  }

  Future<bool> register() async {
    if (tunnel.pcscfIps.isEmpty) {
      SessionLogger.append('VoWiFi', '未获取到 P-CSCF 地址，无法发起 SIP REGISTER');
      return false;
    }

    for (final candidatePcscf in tunnel.pcscfIps) {
      _pcscfIp = candidatePcscf;
      net.disableGmIpsec();
      _srvPortS = 5060;
      _secServerRaw = '';

      final ok = await _registerSinglePcscf(candidatePcscf);
      if (ok) {
        _scheduleReRegister();
        return true;
      }
    }
    return false;
  }

  Future<bool> _registerSinglePcscf(String pcscf) async {
    final hostFmt = tunnel.innerIp.contains(':') ? '[${tunnel.innerIp}]' : tunnel.innerIp;
    final impi = '${card.imsi}@${preset.imsDomain}';
    final callId = 'simer-${DateTime.now().millisecondsSinceEpoch}@$hostFmt';
    final fromTag = 'st${DateTime.now().millisecondsSinceEpoch & 0xFFFFFF}';
    final contactPort = _useIpsec ? _uePortS : 5060;

    final pani = preset.country.isNotEmpty
        ? 'P-Access-Network-Info: IEEE-802.11;i-wlan-node-id="02387a688316";country=${preset.country}'
        : 'P-Access-Network-Info: IEEE-802.11;i-wlan-node-id="02387a688316"';
    final reg1Extra = <String>[
      'Authorization: Digest username="$impi", realm="${preset.imsDomain}", nonce="", uri="sip:${preset.imsDomain}", response=""',
      'Expires: 7200',
      'Allow: INVITE, ACK, OPTIONS, CANCEL, BYE, UPDATE, INFO, PRACK, NOTIFY, MESSAGE',
      'Supported: path, sec-agree',
      pani,
    ];
    if (_useIpsec) {
      reg1Extra.addAll([
        'Require: sec-agree',
        'Proxy-Require: sec-agree',
        'Security-Client: ${_securityClientHeader()}',
      ]);
    }

    final reg1 = _buildSipRequest(
      method: 'REGISTER',
      uri: 'sip:${preset.imsDomain}',
      callId: callId,
      fromTag: fromTag,
      cseq: _cseq++,
      hostFmt: hostFmt,
      viaPort: 5060,
      contactPort: contactPort,
      extraHeaders: reg1Extra,
    );

    SessionLogger.append('VoWiFi', 'REGISTER（未保护）→ $pcscf');
    var resp = await _sendSipWait(reg1, srcPort: 5060, dstPort: 5060, useGmIpsec: false);
    if (resp == null || resp.isEmpty) {
      SessionLogger.append('VoWiFi', 'REGISTER 无响应 ($pcscf)');
      return false;
    }
    if (resp.startsWith('SIP/2.0 200')) {
      _parse200OkHeaders(resp);
      SessionLogger.append('VoWiFi', '已注册，IMPU $_impu');
      return true;
    }

    for (int akaTry = 0; akaTry < 2 && resp != null && resp.startsWith('SIP/2.0 401'); akaTry++) {
      final www = _extractHeader(resp, 'WWW-Authenticate');
      final nonce = _extractQuotedParam(www, 'nonce');
      final realm = _extractQuotedParam(www, 'realm').isNotEmpty ? _extractQuotedParam(www, 'realm') : preset.imsDomain;
      final qop = _extractQuotedParam(www, 'qop');
      final opaque = _extractQuotedParam(www, 'opaque');

      final secSrvList = _extractAllHeaders(resp, 'Security-Server');
      _secServerRaw = secSrvList.join(', ');

      if (nonce.isEmpty) {
        SessionLogger.append('VoWiFi', '401 缺少 nonce, www=$www');
        break;
      }
      final nonceBytes = base64Decode(nonce);
      if (nonceBytes.length < 32) {
        SessionLogger.append('VoWiFi', '401 nonce 长度不足: ${nonceBytes.length}');
        break;
      }

      final rand = Uint8List.fromList(nonceBytes.sublist(0, 16));
      final autn = Uint8List.fromList(nonceBytes.sublist(16, 32));
      final aka = await UsimReader.authenticate(card.readerName, rand, autn);
      if (aka == null) {
        SessionLogger.append('VoWiFi', '401 AKAv1-MD5 USIM 无响应');
        return false;
      }

      if (aka.resync && akaTry == 0) {
        SessionLogger.append('VoWiFi', '401 AKAv1-MD5 返回 AUTS，重同步重试');
        final autsB64 = base64Encode(aka.auts);
        final resyncExtra = <String>[
          'Authorization: Digest username="$impi", realm="$realm", nonce="$nonce", uri="sip:${preset.imsDomain}", response="", auts="$autsB64", algorithm=AKAv1-MD5',
          'Expires: 7200',
          'Allow: INVITE, ACK, OPTIONS, CANCEL, BYE, UPDATE, INFO, PRACK, NOTIFY, MESSAGE',
          'Supported: path, sec-agree',
          pani,
        ];
        if (_useIpsec) {
          resyncExtra.addAll([
            'Require: sec-agree',
            'Proxy-Require: sec-agree',
            'Security-Client: ${_securityClientHeader()}',
            if (_secServerRaw.isNotEmpty) 'Security-Verify: $_secServerRaw',
          ]);
        }
        final resyncReg = _buildSipRequest(
          method: 'REGISTER',
          uri: 'sip:${preset.imsDomain}',
          callId: callId,
          fromTag: fromTag,
          cseq: _cseq++,
          hostFmt: hostFmt,
          viaPort: 5060,
          contactPort: contactPort,
          extraHeaders: resyncExtra,
        );
        resp = await _sendSipWait(resyncReg, srcPort: 5060, dstPort: 5060, useGmIpsec: false);
        continue;
      }

      if (!aka.success) {
        SessionLogger.append('VoWiFi', '401 AKAv1-MD5 USIM 鉴权失败');
        return false;
      }

      bool gmActive = false;
      if (_useIpsec && _secServerRaw.isNotEmpty) {
        final srvSec = _pickSecurityServer(secSrvList);
        if (srvSec != null) {
          _srvPortS = srvSec.portS;
          net.enableGmIpsec(GmIpsecConfig(
            ealg: srvSec.ealg,
            alg: srvSec.alg,
            ck: aka.ck,
            ik: aka.ik,
            uePortC: _uePortC,
            uePortS: _uePortS,
            ueSpiC: _ueSpiC,
            ueSpiS: _ueSpiS,
            srvPortC: srvSec.portC,
            srvPortS: srvSec.portS,
            srvSpiC: srvSec.spiC,
            srvSpiS: srvSec.spiS,
          ));
          gmActive = true;
        }
      }

      final cnonce = SimerFfi.instance.randomBytes(8).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      final useQopAuth = qop.split(',').map((s) => s.trim()).contains('auth');
      final digestResp = computeAkaDigest(
        username: impi,
        realm: realm,
        nonce: nonce,
        method: 'REGISTER',
        uri: 'sip:${preset.imsDomain}',
        res: aka.res,
        qop: useQopAuth ? 'auth' : '',
        nc: '00000001',
        cnonce: cnonce,
      );

      final authParts = <String>[
        'username="$impi"',
        'realm="$realm"',
        'nonce="$nonce"',
        'uri="sip:${preset.imsDomain}"',
        'response="$digestResp"',
        'algorithm=AKAv1-MD5',
        if (useQopAuth) 'qop=auth, nc=00000001, cnonce="$cnonce"',
        if (opaque.isNotEmpty) 'opaque="$opaque"',
      ];

      final reg2Extra = <String>[
        'Authorization: Digest ${authParts.join(', ')}',
        'Expires: 7200',
        'Allow: INVITE, ACK, OPTIONS, CANCEL, BYE, UPDATE, INFO, PRACK, NOTIFY, MESSAGE',
        'Supported: path, sec-agree',
        pani,
      ];
      if (_useIpsec) {
        reg2Extra.addAll([
          'Require: sec-agree',
          'Proxy-Require: sec-agree',
          'Security-Client: ${_securityClientHeader()}',
          if (_secServerRaw.isNotEmpty) 'Security-Verify: $_secServerRaw',
        ]);
      }

      final reg2 = _buildSipRequest(
        method: 'REGISTER',
        uri: 'sip:${preset.imsDomain}',
        callId: callId,
        fromTag: fromTag,
        cseq: _cseq++,
        hostFmt: hostFmt,
        viaPort: gmActive ? _uePortS : 5060,
        contactPort: contactPort,
        extraHeaders: reg2Extra,
      );

      SessionLogger.append('VoWiFi', 'REGISTER${gmActive ? '（IPsec）' : ''}带响应 → $pcscf:$_srvPortS');
      final r2 = await _sendSipWait(
        reg2,
        srcPort: gmActive ? _uePortC : 5060,
        dstPort: _srvPortS,
        useGmIpsec: gmActive,
      );
      if (r2 != null && r2.startsWith('SIP/2.0 200')) {
        _parse200OkHeaders(r2);
        SessionLogger.append('VoWiFi', '已注册，expires=$_regExpires，IMPU $_impu');
        await _sendSubscribeReg(hostFmt, contactPort, gmActive);
        return true;
      }
      final firstLine = (r2 ?? '').split('\r\n').first;
      SessionLogger.append('VoWiFi', 'REGISTER #2 失败 ($pcscf): ${firstLine.isEmpty ? '超时' : firstLine}');
      return false;
    }

    final firstLine = (resp ?? '').split('\r\n').first;
    final warn = resp != null ? _extractHeader(resp, 'Warning') : '';
    SessionLogger.append('VoWiFi', 'REGISTER 意外响应 ($pcscf): ${firstLine.isEmpty ? '超时' : firstLine}${warn.isNotEmpty ? ' | Warning: $warn' : ''}');
    if (resp != null && resp.isNotEmpty) {
      SessionLogger.append('VoWiFi', 'SIP 响应原文:\n${resp.trim()}');
    }
    return false;
  }

  Future<void> _sendSubscribeReg(String hostFmt, int contactPort, bool gmActive) async {
    try {
      final subExtra = <String>[
        'Event: reg',
        'Expires: 600000',
        'Accept: application/reginfo+xml',
        if (_serviceRoute.isNotEmpty) 'Route: $_serviceRoute',
        'P-Access-Network-Info: IEEE-802.11;i-wlan-node-id="020000000000"',
        if (_useIpsec && _secServerRaw.isNotEmpty) ...[
          'Require: sec-agree',
          'Proxy-Require: sec-agree',
          'Security-Verify: $_secServerRaw',
        ],
      ];
      final sub = _buildSipRequest(
        method: 'SUBSCRIBE',
        uri: _impu,
        callId: 'sub-${DateTime.now().millisecondsSinceEpoch}@$hostFmt',
        fromTag: 'sb${DateTime.now().millisecondsSinceEpoch & 0xFFFFFF}',
        cseq: _cseq++,
        hostFmt: hostFmt,
        viaPort: gmActive ? _uePortS : 5060,
        contactPort: contactPort,
        extraHeaders: subExtra,
      );
      final r = await _sendSipWait(
        sub,
        srcPort: gmActive ? _uePortC : 5060,
        dstPort: _srvPortS,
        useGmIpsec: gmActive,
      );
      if (r != null && r.isNotEmpty) {
        SessionLogger.append('VoWiFi', 'SUBSCRIBE reg → ${r.split('\r\n').first}');
      }
    } catch (_) {}
  }

  void _scheduleReRegister() {
    _reRegTimer?.cancel();
    final interval = (_regExpires * 0.5).round().clamp(240, 3600);
    _reRegTimer = Timer.periodic(Duration(seconds: interval), (_) {
      register();
    });
  }

  void _parse200OkHeaders(String resp) {
    final pAssoc = _extractHeader(resp, 'P-Associated-URI');
    if (pAssoc.isNotEmpty) {
      final uris = pAssoc.split(',').map((s) => s.replaceAll(RegExp(r'[<>]'), '').trim()).where((s) => s.isNotEmpty).toList();
      final sipUri = uris.where((u) => u.startsWith('sip:')).firstOrNull;
      if (sipUri != null) _impu = sipUri;
      for (final u in uris) {
        final m = RegExp(r'(?:sip:|tel:)(\+\d{6,16})').firstMatch(u);
        if (m != null) {
          _msisdn = m.group(1)!;
          break;
        }
      }
    }
    final sr = _extractHeader(resp, 'Service-Route');
    if (sr.isNotEmpty) _serviceRoute = sr;
    final exp = _extractHeader(resp, 'Expires');
    final parsedExp = int.tryParse(exp);
    if (parsedExp != null && parsedExp > 0) _regExpires = parsedExp;
  }

  Future<bool> sendSms({required String recipient, required String text, String smsc = ''}) async {
    DialGuard.assertAllowed(recipient);
    final hostFmt = tunnel.innerIp.contains(':') ? '[${tunnel.innerIp}]' : tunnel.innerIp;
    final gmActive = net.hasGmIpsec;
    final pdu = SmsPduCodec.encodeRpSubmit(
      rpRef: _cseq & 0xFF,
      smsc: smsc.isNotEmpty ? smsc : '+447958879900',
      recipient: recipient,
      text: text,
    );
    final msg = _buildSipRequest(
      method: 'MESSAGE',
      uri: 'sip:${preset.imsDomain}',
      callId: 'sms-${DateTime.now().millisecondsSinceEpoch}@$hostFmt',
      fromTag: 'sm${DateTime.now().millisecondsSinceEpoch & 0xFFFFFF}',
      cseq: _cseq++,
      hostFmt: hostFmt,
      viaPort: gmActive ? _uePortS : 5060,
      contactPort: _useIpsec ? _uePortS : 5060,
      contentType: 'application/vnd.3gpp.sms',
      bodyBytes: pdu,
      extraHeaders: [
        if (_serviceRoute.isNotEmpty) 'Route: $_serviceRoute',
        'Request-Disposition: no-fork',
      ],
    );
    final resp = await _sendSipWait(
      msg,
      srcPort: gmActive ? _uePortC : 5060,
      dstPort: _srvPortS,
      useGmIpsec: gmActive,
    );
    return resp != null && (resp.startsWith('SIP/2.0 200') || resp.startsWith('SIP/2.0 202'));
  }

  Future<bool> startCall(String targetNumber) async {
    DialGuard.assertAllowed(targetNumber);
    final hostFmt = tunnel.innerIp.contains(':') ? '[${tunnel.innerIp}]' : tunnel.innerIp;
    final gmActive = net.hasGmIpsec;
    _activeCallId = 'call-${DateTime.now().millisecondsSinceEpoch}@$hostFmt';
    _activeRemoteUri = 'tel:${targetNumber.trim()}';

    final sdp = 'v=0\r\n'
        'o=simer 1 1 IN ${tunnel.innerIp.contains(':') ? 'IP6' : 'IP4'} ${tunnel.innerIp}\r\n'
        's=SimerCall\r\n'
        'c=IN ${tunnel.innerIp.contains(':') ? 'IP6' : 'IP4'} ${tunnel.innerIp}\r\n'
        't=0 0\r\n'
        'm=audio $_rtpPort RTP/AVP 0 8 101\r\n'
        'a=rtpmap:0 PCMU/8000\r\n'
        'a=rtpmap:8 PCMA/8000\r\n'
        'a=rtpmap:101 telephone-event/8000\r\n'
        'a=sendrecv\r\n';

    final inv = _buildSipRequest(
      method: 'INVITE',
      uri: _activeRemoteUri,
      callId: _activeCallId,
      fromTag: 'cl${DateTime.now().millisecondsSinceEpoch & 0xFFFFFF}',
      cseq: _cseq++,
      hostFmt: hostFmt,
      viaPort: gmActive ? _uePortS : 5060,
      contactPort: _useIpsec ? _uePortS : 5060,
      contentType: 'application/sdp',
      bodyBytes: Uint8List.fromList(utf8.encode(sdp)),
      extraHeaders: [
        if (_serviceRoute.isNotEmpty) 'Route: $_serviceRoute',
        'Supported: 100rel',
      ],
    );

    SessionLogger.append('VoWiFi', '通话：INVITE → $targetNumber');
    onCallStateChanged?.call('calling');
    final resp = await _sendSipWait(
      inv,
      srcPort: gmActive ? _uePortC : 5060,
      dstPort: _srvPortS,
      useGmIpsec: gmActive,
    );
    if (resp != null && (resp.startsWith('SIP/2.0 200') || resp.startsWith('SIP/2.0 183'))) {
      _parseSdpMedia(resp);
      rtp.start();
      onCallStateChanged?.call('active');
      return true;
    }
    onCallStateChanged?.call('ended');
    return false;
  }

  Future<void> hangup() async {
    rtp.stop();
    if (_activeCallId.isNotEmpty && _pcscfIp.isNotEmpty) {
      final hostFmt = tunnel.innerIp.contains(':') ? '[${tunnel.innerIp}]' : tunnel.innerIp;
      final gmActive = net.hasGmIpsec;
      final bye = _buildSipRequest(
        method: 'BYE',
        uri: _activeRemoteUri.isNotEmpty ? _activeRemoteUri : 'sip:${preset.imsDomain}',
        callId: _activeCallId,
        fromTag: 'cl${DateTime.now().millisecondsSinceEpoch & 0xFFFFFF}',
        cseq: _cseq++,
        hostFmt: hostFmt,
        viaPort: gmActive ? _uePortS : 5060,
        contactPort: _useIpsec ? _uePortS : 5060,
      );
      await net.sendUdp(
        srcPort: gmActive ? _uePortC : 5060,
        dstIp: _pcscfIp,
        dstPort: _srvPortS,
        payload: bye,
        useGmIpsec: gmActive,
      );
    }
    _activeCallId = '';
    onCallStateChanged?.call('ended');
  }

  void dispose() {
    _reRegTimer?.cancel();
    _reRegTimer = null;
    rtp.stop();
    _reassembler.dispose();
  }

  void _handleUdp(int srcPort, int dstPort, Uint8List payload) {
    if (dstPort == _rtpPort || (_remoteRtpPort > 0 && srcPort == _remoteRtpPort)) {
      rtp.handleIncomingRtp(payload);
      return;
    }
    _handleSipBytes(payload);
  }

  void _handleSipBytes(Uint8List payload, {String? tcpConnKey}) {
    final txt = utf8.decode(payload, allowMalformed: true);
    if (txt.startsWith('SIP/2.0 ')) {
      if (_pendingResp != null && !_pendingResp!.isCompleted) {
        _pendingResp!.complete(txt);
      }
      return;
    }
    if (txt.startsWith('MESSAGE ')) {
      final hdrEnd = txt.indexOf('\r\n\r\n');
      if (hdrEnd > 0 && hdrEnd + 4 < payload.length) {
        final rpBody = Uint8List.fromList(payload.sublist(hdrEnd + 4));
        final decoded = SmsPduCodec.decodeRpData(rpBody);
        if (decoded != null) {
          _reassembler.addPart(decoded);
          final ack = SmsPduCodec.encodeRpAck(decoded.rpRef);
          SessionLogger.append('SMS', '收到短信来自 ${decoded.sender} (${decoded.text.length}字)');
          _send200Ok(txt, tcpConnKey: tcpConnKey);
          _sendInboundSmsRpAck(ack);
          return;
        }
      }
      _send200Ok(txt, tcpConnKey: tcpConnKey);
    } else if (txt.startsWith('NOTIFY ')) {
      _send200Ok(txt, tcpConnKey: tcpConnKey);
    } else if (txt.startsWith('INVITE ')) {
      final from = _extractHeader(txt, 'From');
      _parseSdpMedia(txt);
      onIncomingCall?.call(from);
    } else if (txt.startsWith('BYE ')) {
      rtp.stop();
      _send200Ok(txt, tcpConnKey: tcpConnKey);
      onCallStateChanged?.call('ended');
    }
  }

  Future<void> _sendInboundSmsRpAck(Uint8List ackPdu) async {
    try {
      final hostFmt = tunnel.innerIp.contains(':') ? '[${tunnel.innerIp}]' : tunnel.innerIp;
      final gmActive = net.hasGmIpsec;
      final msg = _buildSipRequest(
        method: 'MESSAGE',
        uri: 'sip:${preset.imsDomain}',
        callId: 'ack-${DateTime.now().millisecondsSinceEpoch}@$hostFmt',
        fromTag: 'ak${DateTime.now().millisecondsSinceEpoch & 0xFFFFFF}',
        cseq: _cseq++,
        hostFmt: hostFmt,
        viaPort: gmActive ? _uePortS : 5060,
        contactPort: _useIpsec ? _uePortS : 5060,
        contentType: 'application/vnd.3gpp.sms',
        bodyBytes: ackPdu,
        extraHeaders: [if (_serviceRoute.isNotEmpty) 'Route: $_serviceRoute'],
      );
      await net.sendUdp(
        srcPort: gmActive ? _uePortC : 5060,
        dstIp: _pcscfIp,
        dstPort: _srvPortS,
        payload: msg,
        maxMtu: preset.maxUdpBytes,
        useGmIpsec: gmActive,
      );
    } catch (_) {}
  }

  Future<void> _send200Ok(String reqTxt, {Uint8List? extraBody, String? tcpConnKey}) async {
    final via = _extractHeader(reqTxt, 'Via');
    final from = _extractHeader(reqTxt, 'From');
    final to = _extractHeader(reqTxt, 'To');
    final callId = _extractHeader(reqTxt, 'Call-ID');
    final cseq = _extractHeader(reqTxt, 'CSeq');
    final hdr =
        'SIP/2.0 200 OK\r\nVia: $via\r\nFrom: $from\r\nTo: $to\r\nCall-ID: $callId\r\nCSeq: $cseq\r\nContent-Length: ${extraBody?.length ?? 0}\r\n\r\n';
    final pkt = Uint8List.fromList([...utf8.encode(hdr), ...(extraBody ?? const <int>[])]);
    if (tcpConnKey != null) {
      await net.sendTcpData(tcpConnKey, pkt, maxMtu: preset.maxUdpBytes);
      return;
    }
    final gmActive = net.hasGmIpsec;
    await net.sendUdp(
      srcPort: gmActive ? _uePortC : 5060,
      dstIp: _pcscfIp,
      dstPort: _srvPortS,
      payload: pkt,
      maxMtu: preset.maxUdpBytes,
      useGmIpsec: gmActive,
    );
  }

  Future<String?> _sendSipWait(
    Uint8List pkt, {
    required int srcPort,
    required int dstPort,
    required bool useGmIpsec,
  }) async {
    _pendingResp = Completer<String>();
    await net.sendUdp(
      srcPort: srcPort,
      dstIp: _pcscfIp,
      dstPort: dstPort,
      payload: pkt,
      maxMtu: preset.maxUdpBytes,
      useGmIpsec: useGmIpsec,
    );
    return _pendingResp!.future.timeout(const Duration(seconds: 5), onTimeout: () => '');
  }

  Uint8List _buildSipRequest({
    required String method,
    required String uri,
    required String callId,
    required String fromTag,
    required int cseq,
    required String hostFmt,
    required int viaPort,
    required int contactPort,
    List<String> extraHeaders = const [],
    String contentType = '',
    Uint8List? bodyBytes,
  }) {
    final branch = 'z9hG4bK${DateTime.now().microsecondsSinceEpoch}';
    final sb = StringBuffer()
      ..write('$method $uri SIP/2.0\r\n')
      ..write('Via: SIP/2.0/UDP $hostFmt:$viaPort;branch=$branch;rport\r\n')
      ..write('From: <$_impu>;tag=$fromTag\r\n')
      ..write('To: <${method == 'REGISTER' ? _impu : uri}>\r\n')
      ..write('Call-ID: $callId\r\n')
      ..write('CSeq: $cseq $method\r\n')
      ..write(
          'Contact: <sip:${card.imsi}@$hostFmt:$contactPort>;+g.3gpp.icsi-ref="urn%3Aurn-7%3A3gpp-service.ims.icsi.mmtel";+g.3gpp.smsip;+sip.instance="<urn:gsma:imei:$_imeiFmt>"\r\n')
      ..write('Max-Forwards: 70\r\n')
      ..write('User-Agent: SimerDesktop/0.1.0\r\n');
    for (final h in extraHeaders) {
      sb.write('$h\r\n');
    }
    if (contentType.isNotEmpty) sb.write('Content-Type: $contentType\r\n');
    sb.write('Content-Length: ${bodyBytes?.length ?? 0}\r\n\r\n');
    return Uint8List.fromList([...utf8.encode(sb.toString()), ...(bodyBytes ?? const <int>[])]);
  }

  void _parseSdpMedia(String sip) {
    final mMatch = RegExp(r'm=audio\s+(\d+)').firstMatch(sip);
    final cMatch = RegExp(r'c=IN\s+IP[46]\s+([^\r\n]+)').firstMatch(sip);
    if (mMatch != null) _remoteRtpPort = int.tryParse(mMatch.group(1) ?? '') ?? 0;
    if (cMatch != null) _remoteRtpIp = cMatch.group(1)?.trim() ?? '';
  }

  static String computeAkaDigest({
    required String username,
    required String realm,
    required String nonce,
    required String method,
    required String uri,
    required Uint8List res,
    String qop = '',
    String nc = '00000001',
    String cnonce = '',
  }) {
    final ffi = SimerFfi.instance;
    final a1 = Uint8List.fromList([...utf8.encode('$username:$realm:'), ...res]);
    final ha1 = _hex(ffi.hash(1, a1));
    final ha2 = _hex(ffi.hash(1, Uint8List.fromList(utf8.encode('$method:$uri'))));
    if (qop == 'auth' && cnonce.isNotEmpty) {
      return _hex(ffi.hash(1, Uint8List.fromList(utf8.encode('$ha1:$nonce:$nc:$cnonce:auth:$ha2'))));
    }
    return _hex(ffi.hash(1, Uint8List.fromList(utf8.encode('$ha1:$nonce:$ha2'))));
  }

  static ({String alg, String ealg, int spiC, int spiS, int portC, int portS})? _pickSecurityServer(
      List<String> headerValues) {
    final entries = <String>[];
    for (final h in headerValues) {
      entries.addAll(h.split(','));
    }
    for (final preferEalg in const ['aes-cbc', 'null']) {
      for (final raw in entries) {
        final s = raw.trim().toLowerCase();
        if (!s.startsWith('ipsec-3gpp')) continue;
        final ealg = _extractSecParam(s, 'ealg');
        final alg = _extractSecParam(s, 'alg');
        if (ealg != preferEalg) continue;
        if (alg != 'hmac-sha-1-96' && alg != 'hmac-md5-96') continue;
        final spiC = int.tryParse(_extractSecParam(s, 'spi-c')) ?? 0;
        final spiS = int.tryParse(_extractSecParam(s, 'spi-s')) ?? 0;
        final portC = int.tryParse(_extractSecParam(s, 'port-c')) ?? 0;
        final portS = int.tryParse(_extractSecParam(s, 'port-s')) ?? 0;
        if (spiS > 0 && portS > 0) {
          return (alg: alg, ealg: ealg, spiC: spiC, spiS: spiS, portC: portC, portS: portS);
        }
      }
    }
    return null;
  }

  static String _extractSecParam(String entry, String key) {
    final m = RegExp('(?:^|[;\\s])$key=([^;\\s,]+)').firstMatch(entry);
    return m?.group(1) ?? '';
  }

  static String _hex(Uint8List b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

  static String _unfoldSipHeaders(String sip) => sip.replaceAll(RegExp(r'\r?\n[ \t]+'), ' ');

  static String _extractHeader(String sip, String name) {
    final unfolded = _unfoldSipHeaders(sip);
    final m = RegExp('^$name:\\s*(.+)\$', caseSensitive: false, multiLine: true).firstMatch(unfolded);
    return m?.group(1)?.trim() ?? '';
  }

  static List<String> _extractAllHeaders(String sip, String name) {
    final unfolded = _unfoldSipHeaders(sip);
    return RegExp('^$name:\\s*(.+)\$', caseSensitive: false, multiLine: true)
        .allMatches(unfolded)
        .map((m) => m.group(1)?.trim() ?? '')
        .where((s) => s.isNotEmpty)
        .toList();
  }

  static String _extractQuotedParam(String sip, String param) {
    final m = RegExp('$param="([^"]*)"').firstMatch(sip);
    return m?.group(1) ?? '';
  }
}
