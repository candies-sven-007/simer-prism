import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../core/models.dart';
import '../core/session_logger.dart';
import '../native/simer_ffi.dart';
import 'usim_reader.dart';

class IkeTunnelKeys {
  final String innerIp;
  final String innerIpv4;
  final String innerIpv6;
  final List<String> pcscfIps;
  final int espSpiOut;
  final int espSpiIn;
  final Uint8List encKeyOut;
  final Uint8List intKeyOut;
  final Uint8List encKeyIn;
  final Uint8List intKeyIn;
  final int encAlgBits;
  final bool useSha256;
  final int integrityAlgId; // 2=SHA1, 3=SHA256, 4=SHA512
  final int childEncBits;
  final int childIntegAlgId; // 2=SHA1, 3=SHA256, 4=SHA512
  final int childIcvLen; // 12, 16, 32
  final Uint8List spiI;
  final Uint8List spiR;
  final Uint8List skD;
  final Uint8List skAi;
  final Uint8List skAr;
  final Uint8List skEi;
  final Uint8List skEr;

  const IkeTunnelKeys({
    required this.innerIp,
    this.innerIpv4 = '',
    this.innerIpv6 = '',
    required this.pcscfIps,
    required this.espSpiOut,
    required this.espSpiIn,
    required this.encKeyOut,
    required this.intKeyOut,
    required this.encKeyIn,
    required this.intKeyIn,
    required this.encAlgBits,
    required this.useSha256,
    this.integrityAlgId = 3,
    int? childEncBits,
    int? childIntegAlgId,
    int? childIcvLen,
    required this.spiI,
    required this.spiR,
    required this.skD,
    required this.skAi,
    required this.skAr,
    required this.skEi,
    required this.skEr,
  })  : childEncBits = childEncBits ?? encAlgBits,
        childIntegAlgId = childIntegAlgId ?? integrityAlgId,
        childIcvLen = childIcvLen ?? (integrityAlgId == 4 ? 32 : (integrityAlgId == 3 ? 16 : 12));
}

class IkeV2Engine {
  // RFC 7296 Payload Types
  static const int _pNone = 0;
  static const int _pSa = 33;
  static const int _pKe = 34;
  static const int _pIdi = 35;
  static const int _pIdr = 36;
  static const int _pAuth = 39;
  static const int _pNonce = 40;
  static const int _pNotify = 41;
  static const int _pDelete = 42;
  static const int _pTsi = 44;
  static const int _pTsr = 45;
  static const int _pSk = 46;
  static const int _pCp = 47;
  static const int _pEap = 48;

  // RFC 2409 Group 2 (1024-bit MODP)
  static final BigInt _modp1024P = BigInt.parse(
    'FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD1'
    '29024E088A67CC74020BBEA63B139B22514A08798E3404DD'
    'EF9519B3CD3A431B302B0A6DF25F14374FE1356D6D51C245'
    'E485B576625E7EC6F44C42E9A637ED6B0BFF5CB6F406B7ED'
    'EE386BFB5A899FA5AE9F24117C4B1FE649286651ECE65381'
    'FFFFFFFFFFFFFFFF',
    radix: 16,
  );

  // RFC 3526 Group 14 (2048-bit MODP)
  static final BigInt _modp2048P = BigInt.parse(
    'FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD1'
    '29024E088A67CC74020BBEA63B139B22514A08798E3404DD'
    'EF9519B3CD3A431B302B0A6DF25F14374FE1356D6D51C245'
    'E485B576625E7EC6F44C42E9A637ED6B0BFF5CB6F406B7ED'
    'EE386BFB5A899FA5AE9F24117C4B1FE649286651ECE45B3D'
    'C2007CB8A163BF0598DA48361C55D39A69163FA8FD24CF5F'
    '83655D23DCA3AD961C62F356208552BB9ED529077096966D'
    '670C354E4ABC9804F1746C08CA18217C32905E462E36CE3B'
    'E39E772C180E86039B2783A2EC07A28FB5C55DF06F4C52C9'
    'DE2BCBF6955817183995497CEA956AE515D2261898FA0510'
    '15728E5A8AACAA68FFFFFFFFFFFFFFFF',
    radix: 16,
  );
  static final BigInt _g = BigInt.from(2);

  RawDatagramSocket? _udp;
  StreamSubscription<RawSocketEvent>? _sockSub;
  Completer<Uint8List?>? _pendingHandshake;
  void Function(Uint8List espPacket)? _onEspCallback;
  Timer? _natKeepaliveTimer;

  InternetAddress? _epdgAddr;
  int _port = 500;
  bool _natT = false;
  int _msgId = 0;

  Uint8List _spiI = Uint8List(8);
  Uint8List _spiR = Uint8List(8);
  Uint8List _skEi = Uint8List(0);
  Uint8List _skEr = Uint8List(0);
  Uint8List _skAi = Uint8List(0);
  int _ikeIntegAlgId = 3;
  int _ikeMacBytes = 16;

  /// RFC 7296 Section 2.13 PRF+ key expansion
  static Uint8List prfPlus(int hmacAlgId, Uint8List key, Uint8List seed, int neededLen) {
    final ffi = SimerFfi.instance;
    final out = BytesBuilder();
    Uint8List prevT = Uint8List(0);
    int round = 1;
    while (out.length < neededLen) {
      final inp = BytesBuilder()
        ..add(prevT)
        ..add(seed)
        ..addByte(round++);
      prevT = ffi.hmac(hmacAlgId, key, inp.toBytes());
      out.add(prevT);
    }
    return Uint8List.fromList(out.toBytes().sublist(0, neededLen));
  }

  static Uint8List bigIntToBytes(BigInt n, int length) {
    var hex = n.toRadixString(16);
    if (hex.length.isOdd) hex = '0$hex';
    final raw = Uint8List(hex.length ~/ 2);
    for (int i = 0; i < raw.length; i++) {
      raw[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    }
    if (raw.length == length) return raw;
    if (raw.length > length) return Uint8List.fromList(raw.sublist(raw.length - length));
    final padded = Uint8List(length);
    padded.setRange(length - raw.length, length, raw);
    return padded;
  }

  static BigInt bytesToBigInt(Uint8List b) =>
      BigInt.parse(b.map((x) => x.toRadixString(16).padLeft(2, '0')).join(), radix: 16);

  Future<IkeTunnelKeys> connect({
    required SimCardInfo card,
    required CarrierPreset preset,
    required InternetAddress epdgAddress,
    void Function(int step, String text)? onProgress,
  }) async {
    final ffi = SimerFfi.instance;
    _epdgAddr = epdgAddress;
    _port = 500;
    _natT = false;
    _msgId = 0;
    _spiI = ffi.randomBytes(8);
    _spiR = Uint8List(8);

    // Order SA transforms by preset preference first, followed by fallbacks
    final ikeEncPrefs = _orderedEncBits(preset.raw['ikeEncryption']);
    final ikePrfPrefs = _orderedPrfIds(preset.raw['ikePRF'] ?? preset.raw['ikeIntegrity']);
    final ikeIntegPrefs = _orderedIntegIds(preset.raw['ikeIntegrity']);
    final dhPrefs = _orderedDhGroups(preset.raw['ikeDH']);

    final bindAddr = epdgAddress.type == InternetAddressType.IPv6 ? InternetAddress.anyIPv6 : InternetAddress.anyIPv4;
    _udp = await RawDatagramSocket.bind(bindAddr, 0);
    _sockSub = _udp!.listen(_handleSocketEvent);

    int dhGroup = dhPrefs.first;
    Uint8List? cookie;
    late BigInt dhPriv;
    late Uint8List ni;
    late Uint8List acceptedInitPacket;
    late Uint8List initResp;
    late Map<int, List<Uint8List>> initAll;

    for (int attempt = 0; attempt < 3; attempt++) {
      final pMod = dhGroup == 2 ? _modp1024P : _modp2048P;
      final keLen = dhGroup == 2 ? 128 : 256;
      dhPriv = bytesToBigInt(ffi.randomBytes(32));
      final dhPub = _g.modPow(dhPriv, pMod);
      final keData = bigIntToBytes(dhPub, keLen);
      ni = ffi.randomBytes(32);

      final dhOrder = [dhGroup, ...dhPrefs.where((g) => g != dhGroup)];
      SessionLogger.append(
        'VoWiFi',
        'IKE_SA_INIT → ${epdgAddress.address} (DH modp${dhGroup == 2 ? 1024 : 2048}, '
        'enc=${ikeEncPrefs.join('/')}, prf=${ikePrfPrefs.join('/')}, int=${ikeIntegPrefs.join('/')})',
      );

      final initPacket = _buildIkeSaInit(
        keData,
        ni,
        epdgAddress,
        _udp!.port,
        dhGroup: dhGroup,
        encBitsOrder: ikeEncPrefs,
        prfOrder: ikePrfPrefs,
        integOrder: ikeIntegPrefs,
        dhOrder: dhOrder,
        cookie: cookie,
      );
      final resp = await _sendAndRecvWithRetry(initPacket, retries: 2, timeout: const Duration(milliseconds: 3500));
      if (resp == null || resp.length < 28) {
        throw StateError('IKE_SA_INIT 无应答或超时');
      }

      initAll = _parseAllPayloads(resp);
      final notifies = initAll[_pNotify] ?? const <Uint8List>[];
      var handledRetry = false;
      for (final n in notifies) {
        if (n.length < 4) continue;
        final nType = (n[2] << 8) | n[3];
        if (nType == 16390 && n.length > 4) {
          // COOKIE
          cookie = Uint8List.fromList(n.sublist(4));
          SessionLogger.append('VoWiFi', 'IKE_SA_INIT 收到 COOKIE (${cookie.length}B)，重发');
          handledRetry = true;
          break;
        }
        if (nType == 17 && n.length >= 6) {
          // INVALID_KE_PAYLOAD
          final wantedDh = (n[4] << 8) | n[5];
          if (wantedDh == 2 || wantedDh == 14) {
            dhGroup = wantedDh;
            SessionLogger.append('VoWiFi', 'ePDG 要求 DH 群 modp${wantedDh == 2 ? 1024 : 2048}，重发');
            handledRetry = true;
            break;
          }
        }
      }
      if (handledRetry) continue;

      if ((initAll[_pKe]?.isNotEmpty ?? false) && (initAll[_pNonce]?.isNotEmpty ?? false)) {
        acceptedInitPacket = initPacket;
        initResp = resp;
        break;
      }

      final nCodes = notifies.where((n) => n.length >= 4).map((n) => (n[2] << 8) | n[3]).toList();
      throw StateError('IKE_SA_INIT 响应异常: keys=${initAll.keys.toList()}, notify=$nCodes');
    }

    _spiR = Uint8List.fromList(initResp.sublist(8, 16));
    final keResp = initAll[_pKe]!.first;
    final nr = initAll[_pNonce]!.first;
    final saResp = initAll[_pSa]?.firstOrNull;
    if (keResp.length < 8) {
      throw StateError('IKE_SA_INIT 响应 KE 长度异常');
    }

    final neg = saResp != null
        ? _parseChosenSaTransforms(saResp, isChild: false)
        : (encBits: ikeEncPrefs.first, prfId: ikePrfPrefs.first, integId: ikeIntegPrefs.first, spiOut: 0);

    final encKeyBytes = neg.encBits == 128 ? 16 : 32;
    final prfAlgId = _prfIdToCngAlg(neg.prfId);
    final prfKeyBytes = _cngAlgHashBytes(prfAlgId);
    final integAlgId = _integIdToCngAlg(neg.integId);
    final integKeyBytes = _cngAlgHashBytes(integAlgId);
    final macBytes = _integIdToMacBytes(neg.integId);

    final pMod = dhGroup == 2 ? _modp1024P : _modp2048P;
    final keLen = dhGroup == 2 ? 128 : 256;
    final peerPub = bytesToBigInt(Uint8List.fromList(keResp.sublist(4)));
    final sharedSecret = bigIntToBytes(peerPub.modPow(dhPriv, pMod), keLen);

    // Derive SKEYSEED + 7 IKE keys
    final skeyseed = ffi.hmac(prfAlgId, Uint8List.fromList([...ni, ...nr]), sharedSecret);
    final seed = Uint8List.fromList([...ni, ...nr, ..._spiI, ..._spiR]);
    // SK_d(prf) + SK_ai(integ) + SK_ar(integ) + SK_ei(enc) + SK_er(enc) + SK_pi(prf) + SK_pr(prf)
    final totalMat = prfKeyBytes * 3 + integKeyBytes * 2 + encKeyBytes * 2;
    final keymat = prfPlus(prfAlgId, skeyseed, seed, totalMat);
    int o = 0;
    final skD = Uint8List.fromList(keymat.sublist(o, o += prfKeyBytes));
    final skAi = Uint8List.fromList(keymat.sublist(o, o += integKeyBytes));
    final skAr = Uint8List.fromList(keymat.sublist(o, o += integKeyBytes));
    final skEi = Uint8List.fromList(keymat.sublist(o, o += encKeyBytes));
    final skEr = Uint8List.fromList(keymat.sublist(o, o += encKeyBytes));
    final skPi = Uint8List.fromList(keymat.sublist(o, o += prfKeyBytes));

    _skEi = skEi;
    _skEr = skEr;
    _skAi = skAi;
    _ikeIntegAlgId = integAlgId;
    _ikeMacBytes = macBytes;

    SessionLogger.append(
      'VoWiFi',
      'IKE_SA_INIT 完成：AES-${neg.encBits} / PRF=${_algLabel(prfAlgId)} / INTEG=${_algLabel(integAlgId)}',
    );

    // Switch to NAT-T 4500 if IPv4 NAT-T
    if (epdgAddress.type == InternetAddressType.IPv4) {
      _port = 4500;
      _natT = true;
    }

    final nai = _buildNai(card, preset);
    final apn = (preset.raw['apn'] ?? 'ims').toString();
    final pcscfAttrs = _mergePcscfAttrs(preset.raw['pcscfAttrs']);

    SessionLogger.append('VoWiFi', 'IKE_AUTH #1（EAP 开始），身份 $nai，APN=$apn, ipStack=${preset.ipType}');

    final espSpiInBytes = ffi.randomBytes(4);
    final espSpiIn = ByteData.sublistView(espSpiInBytes).getUint32(0);
    final idBody = Uint8List.fromList([3, 0, 0, 0, ...utf8.encode(nai)]); // ID_RFC822_ADDR

    final childEncPrefs = _orderedEncBits(preset.raw['childEncryption']);
    final childIntegPrefs = _orderedIntegIds(preset.raw['childIntegrity']);

    _msgId = 1;
    final auth1Inner = _buildIkeAuth1(
      idBody: idBody,
      apn: apn,
      spiIn: espSpiInBytes,
      ipType: preset.ipType,
      pcscfAttrs: pcscfAttrs,
      encOrder: childEncPrefs,
      integOrder: childIntegPrefs,
    );
    final auth1Pkt = _wrapEncryptedIke(_pIdi, _msgId, auth1Inner, skEi, skAi, integAlgId, macBytes);
    final auth1Resp = await _sendAndRecvWithRetry(auth1Pkt, retries: 1, timeout: const Duration(seconds: 6));
    if (auth1Resp == null) {
      throw StateError('IKE_AUTH #1 无应答');
    }
    final auth1Plain = _unwrapEncryptedIke(auth1Resp, skEr, macBytes);
    var authAll = _parseAllRawPayloadChain(auth1Plain.firstPayload, auth1Plain.body);

    Uint8List? eapReq = authAll[_pEap]?.firstOrNull;
    Uint8List? msk;
    final eapTranscript = BytesBuilder();

    for (int round = 0; round < 4; round++) {
      if (eapReq == null || eapReq.length < 5) {
        final notifies = authAll[_pNotify] ?? const <Uint8List>[];
        final nCodes = notifies.where((n) => n.length >= 4).map((n) => (n[2] << 8) | n[3]).toList();
        throw StateError('IKE_AUTH 未返回 EAP 载荷: keys=${authAll.keys.toList()}, notify=$nCodes');
      }

      final eapCode = eapReq[0];
      final eapId = eapReq[1];
      final eapType = eapReq[4];
      final subtype = eapReq.length > 5 ? eapReq[5] : 0;

      if (eapCode == 3) {
        // EAP-Success
        break;
      }
      if (eapCode == 4) {
        throw StateError('EAP-Failure');
      }

      Uint8List? eapReply;
      if (eapType == 1) {
        // EAP-Request/Identity
        SessionLogger.append('VoWiFi', 'EAP 请求 Identity (id=$eapId)');
        final idBytes = utf8.encode(nai);
        final total = 5 + idBytes.length;
        eapReply = Uint8List.fromList([2, eapId, (total >> 8) & 0xFF, total & 0xFF, 1, ...idBytes]);
      } else if (eapType == 23 && subtype == 5) {
        // EAP-AKA / AKA-Identity
        SessionLogger.append('VoWiFi', 'EAP-AKA 请求 AKA-Identity (id=$eapId)');
        eapTranscript.add(eapReq);
        eapReply = _buildEapAkaIdentityResponse(eapId, nai);
        eapTranscript.add(eapReply);
      } else if (eapType == 23 && subtype == 12) {
        // AKA-Notification
        final attrs = eapReq.length > 8 ? _parseEapAkaAttrs(Uint8List.fromList(eapReq.sublist(8))) : const <int, Uint8List>{};
        final notifVal = attrs[12];
        final code = (notifVal != null && notifVal.length >= 2) ? ((notifVal[0] << 8) | notifVal[1]) : -1;
        throw StateError('EAP-AKA 收到 AKA-Notification (code=$code)');
      } else if (eapType == 23 && subtype == 1) {
        // AKA-Challenge
        if (eapReq.length < 8) {
          throw StateError('EAP-AKA Challenge 长度不足');
        }
        onProgress?.call(3, '正在进行 USIM 鉴权…');
        final akaAttrs = _parseEapAkaAttrs(Uint8List.fromList(eapReq.sublist(8)));
        final rand16 = akaAttrs[1];
        final autn16 = akaAttrs[2];
        if (rand16 == null || autn16 == null || rand16.length < 18 || autn16.length < 18) {
          throw StateError('EAP-AKA Challenge 缺少 AT_RAND/AT_AUTN (attrs=${akaAttrs.keys.toList()})');
        }

        final authRes = await UsimReader.authenticate(
          card.readerName,
          Uint8List.fromList(rand16.sublist(2, 18)),
          Uint8List.fromList(autn16.sublist(2, 18)),
        );
        if (authRes == null) {
          throw StateError('USIM AUTHENTICATE 无响应');
        }
        if (authRes.resync) {
          SessionLogger.append('VoWiFi', 'USIM 返回同步失败 (AUTS)，发送 AKA-Synchronization-Failure');
          eapReply = _buildEapAkaSyncFailure(eapId, authRes.auts);
        } else if (!authRes.success) {
          throw StateError('USIM AUTHENTICATE 失败');
        } else {
          // RFC 4187 §7: MK = SHA1(Identity | IK | CK)
          // PRF(MK, 160) -> K_encr(0..16) | K_aut(16..32) | MSK(32..96) | EMSK(96..160)
          final mkInput = utf8.encode(nai) + authRes.ik + authRes.ck;
          final mk = ffi.hash(2, Uint8List.fromList(mkInput));
          final eapKeymat = _eapPrf(mk, 160);
          final kAut = Uint8List.fromList(eapKeymat.sublist(16, 32));
          msk = Uint8List.fromList(eapKeymat.sublist(32, 96));

          final srvCheckcode = akaAttrs[134];
          eapReply = _buildEapAkaChallengeResponse(
            eapId,
            authRes.res,
            kAut,
            serverCheckcode: srvCheckcode,
          );
        }
      } else {
        throw StateError('不支持的 EAP 请求: type=$eapType subtype=$subtype');
      }

      _msgId++;
      final nextIke = _wrapEncryptedIke(_pEap, _msgId, _buildPayload(_pNone, eapReply), skEi, skAi, integAlgId, macBytes);
      final nextResp = await _sendAndRecvWithRetry(nextIke, retries: 1, timeout: const Duration(seconds: 6));
      if (nextResp == null) {
        throw StateError('IKE_AUTH (msgId=$_msgId) 无应答');
      }
      final nextPlain = _unwrapEncryptedIke(nextResp, skEr, macBytes);
      authAll = _parseAllRawPayloadChain(nextPlain.firstPayload, nextPlain.body);
      eapReq = authAll[_pEap]?.firstOrNull;
      if (eapReq != null && eapReq.isNotEmpty && eapReq[0] == 3) {
        break; // EAP-Success
      }
    }

    if (eapReq == null || eapReq.isEmpty || eapReq[0] != 3 || msk == null) {
      throw StateError('EAP-AKA 认证未返回 Success');
    }
    SessionLogger.append('VoWiFi', 'EAP-AKA 成功，发送 RFC 7296 AUTH');

    // RFC 7296 §2.15 AUTH = PRF(PRF(MSK[64B], "Key Pad for IKEv2"), acceptedInitPacket | Nr | PRF(SK_pi, IDi'))
    _msgId++;
    final idHash = ffi.hmac(prfAlgId, skPi, idBody);
    final authOctets = Uint8List.fromList([...acceptedInitPacket, ...nr, ...idHash]);
    final authKey = ffi.hmac(prfAlgId, msk, Uint8List.fromList(utf8.encode('Key Pad for IKEv2')));
    final authVal = ffi.hmac(prfAlgId, authKey, authOctets);
    final auth3Inner = _buildPayload(_pNone, Uint8List.fromList([2, 0, 0, 0, ...authVal]));
    final auth3Pkt = _wrapEncryptedIke(_pAuth, _msgId, auth3Inner, skEi, skAi, integAlgId, macBytes);
    final auth3Resp = await _sendAndRecvWithRetry(auth3Pkt, retries: 1, timeout: const Duration(seconds: 6));
    if (auth3Resp == null) throw StateError('IKE_AUTH 最终 AUTH 无应答');

    final auth3Plain = _unwrapEncryptedIke(auth3Resp, skEr, macBytes);
    final auth3All = _parseAllRawPayloadChain(auth3Plain.firstPayload, auth3Plain.body);
    final cp = auth3All[_pCp]?.firstOrNull;
    final sa2 = auth3All[_pSa]?.firstOrNull;
    if (cp == null || sa2 == null) {
      final nCodes = (auth3All[_pNotify] ?? const <Uint8List>[])
          .where((n) => n.length >= 4)
          .map((n) => (n[2] << 8) | n[3])
          .toList();
      throw StateError('IKE_AUTH 认证被拒绝: keys=${auth3All.keys.toList()}, notify=$nCodes');
    }

    String innerV4 = '';
    String innerV6 = '';
    final pcscfs = <String>[];
    if (cp.length > 4) {
      int off = 4;
      while (off + 4 <= cp.length) {
        final attrType = ((cp[off] << 8) | cp[off + 1]) & 0x7FFF;
        final attrLen = (cp[off + 2] << 8) | cp[off + 3];
        off += 4;
        if (off + attrLen > cp.length) break;
        final val = cp.sublist(off, off + attrLen);
        if (attrType == 1 && val.length >= 4) {
          innerV4 = val.sublist(0, 4).join('.');
        } else if (attrType == 8 && val.length >= 16) {
          innerV6 = _formatIpv6(val.sublist(0, 16));
        } else if ((attrType == 20 || attrType == 16384) && val.length >= 4) {
          pcscfs.add(val.sublist(0, 4).join('.'));
        } else if ((attrType == 21 || attrType == 16386 || attrType == 16390) && val.length >= 16) {
          pcscfs.add(_formatIpv6(val.sublist(0, 16)));
        }
        off += attrLen;
      }
    }

    // Match inner IP family to primary P-CSCF family
    String innerIp;
    if (pcscfs.isNotEmpty && pcscfs.first.contains(':') && innerV6.isNotEmpty) {
      innerIp = innerV6;
    } else if (pcscfs.isNotEmpty && !pcscfs.first.contains(':') && innerV4.isNotEmpty) {
      innerIp = innerV4;
    } else {
      innerIp = innerV6.isNotEmpty ? innerV6 : (innerV4.isNotEmpty ? innerV4 : '10.0.0.2');
    }

    final childNeg = _parseChosenSaTransforms(sa2, isChild: true);
    final childEncBytes = childNeg.encBits == 128 ? 16 : 32;
    final childIntegAlgId = _integIdToCngAlg(childNeg.integId);
    final childIntegKeyBytes = _cngAlgHashBytes(childIntegAlgId);
    final childIcvLen = _integIdToMacBytes(childNeg.integId);
    final espSpiOut = childNeg.spiOut != 0 ? childNeg.spiOut : 1;

    final childMatNeed = (childEncBytes + childIntegKeyBytes) * 2;
    final childKeymat = prfPlus(prfAlgId, skD, Uint8List.fromList([...ni, ...nr]), childMatNeed);
    int co = 0;
    final encOut = Uint8List.fromList(childKeymat.sublist(co, co += childEncBytes));
    final intOut = Uint8List.fromList(childKeymat.sublist(co, co += childIntegKeyBytes));
    final encIn = Uint8List.fromList(childKeymat.sublist(co, co += childEncBytes));
    final intIn = Uint8List.fromList(childKeymat.sublist(co, co += childIntegKeyBytes));

    SessionLogger.append(
      'VoWiFi',
      '隧道就绪：内层 $innerIp，P-CSCF ${pcscfs.join(', ')} (Child AES-${childNeg.encBits}/${_algLabel(childIntegAlgId)})',
    );

    final keepaliveSec = (preset.raw['natKeepaliveSeconds'] as num?)?.toInt() ?? 20;
    if (_natT && keepaliveSec > 0) {
      _natKeepaliveTimer?.cancel();
      _natKeepaliveTimer = Timer.periodic(Duration(seconds: keepaliveSec), (_) {
        final sock = _udp;
        final addr = _epdgAddr;
        if (sock != null && addr != null) {
          sock.send(const [0xFF], addr, _port);
        }
      });
    }

    return IkeTunnelKeys(
      innerIp: innerIp,
      innerIpv4: innerV4,
      innerIpv6: innerV6,
      pcscfIps: pcscfs,
      espSpiOut: espSpiOut,
      espSpiIn: espSpiIn,
      encKeyOut: encOut,
      intKeyOut: intOut,
      encKeyIn: encIn,
      intKeyIn: intIn,
      encAlgBits: childNeg.encBits,
      useSha256: childIntegAlgId == 3,
      integrityAlgId: childIntegAlgId,
      childEncBits: childNeg.encBits,
      childIntegAlgId: childIntegAlgId,
      childIcvLen: childIcvLen,
      spiI: _spiI,
      spiR: _spiR,
      skD: skD,
      skAi: skAi,
      skAr: skAr,
      skEi: skEi,
      skEr: skEr,
    );
  }

  void _handleSocketEvent(RawSocketEvent ev) {
    if (ev != RawSocketEvent.read) return;
    final dg = _udp?.receive();
    if (dg == null || dg.data.isEmpty) return;

    final pending = _pendingHandshake;
    if (pending != null && !pending.isCompleted) {
      var payload = dg.data;
      if (_natT) {
        if (payload.length > 4 && payload[0] == 0 && payload[1] == 0 && payload[2] == 0 && payload[3] == 0) {
          payload = Uint8List.fromList(payload.sublist(4));
          pending.complete(payload);
        }
        // Ignore non-IKE packets (e.g. early ESP / NAT keepalive) while waiting for IKE handshake reply
        return;
      }
      pending.complete(payload);
      return;
    }

    // Handle post-handshake IKE INFORMATIONAL (DPD) packets on UDP 4500 / 500
    final data = dg.data;
    if (_natT && data.length >= 32 && data[0] == 0 && data[1] == 0 && data[2] == 0 && data[3] == 0) {
      _handlePostHandshakeIke(Uint8List.fromList(data.sublist(4)));
      return;
    }
    if (!_natT && data.length >= 28 && _matchesSpi(data)) {
      _handlePostHandshakeIke(data);
      return;
    }

    final onEsp = _onEspCallback;
    if (onEsp != null && data.length >= 8) {
      if (data[0] == 0 && data[1] == 0 && data[2] == 0 && data[3] == 0) return;
      onEsp(data);
    }
  }

  bool _matchesSpi(Uint8List pkt) {
    if (pkt.length < 16) return false;
    for (int i = 0; i < 8; i++) {
      if (pkt[i] != _spiI[i] || pkt[8 + i] != _spiR[i]) return false;
    }
    return true;
  }

  void _handlePostHandshakeIke(Uint8List ikePkt) {
    if (ikePkt.length < 28) return;
    final exch = ikePkt[18];
    final flags = ikePkt[19];
    final msgId = ByteData.sublistView(ikePkt, 20, 24).getUint32(0);
    if (exch == 37 && (flags & 0x20) == 0 && _skEi.isNotEmpty && _skAi.isNotEmpty) {
      // Reply to ePDG DPD / INFORMATIONAL request with empty encrypted INFORMATIONAL response
      final resp = _wrapEncryptedIke(
        _pNone,
        msgId,
        Uint8List(0),
        _skEi,
        _skAi,
        _ikeIntegAlgId,
        _ikeMacBytes,
        flags: 0x28, // Initiator + Response (or 0x20 Responder)
      );
      // Initiator sends response with flags=0x28 (I=1, R=1)
      final wire = _natT ? Uint8List.fromList([0, 0, 0, 0, ...resp]) : resp;
      if (_udp != null && _epdgAddr != null) {
        _udp!.send(wire, _epdgAddr!, _port);
      }
    }
  }

  Future<void> sendRawEsp(Uint8List espPacket) async {
    final sock = _udp;
    final addr = _epdgAddr;
    if (sock == null || addr == null) return;
    sock.send(espPacket, addr, _port);
  }

  void listenEsp(void Function(Uint8List espPacket) onEsp) {
    _onEspCallback = onEsp;
  }

  Future<void> sendDeleteAndClose() async {
    try {
      if (_udp != null && _epdgAddr != null && _skEi.isNotEmpty && _skAi.isNotEmpty) {
        _msgId++;
        // Delete IKE SA (Protocol ID = 1, SPI size = 0, Num SPIs = 0)
        final delBody = Uint8List.fromList([1, 0, 0, 0]);
        final delInner = _buildPayload(_pNone, delBody);
        final delPkt = _wrapEncryptedIke(_pDelete, _msgId, delInner, _skEi, _skAi, _ikeIntegAlgId, _ikeMacBytes);
        final wire = _natT ? Uint8List.fromList([0, 0, 0, 0, ...delPkt]) : delPkt;
        _udp!.send(wire, _epdgAddr!, _port);
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
    } catch (_) {}
    await close();
  }

  Future<void> close() async {
    _natKeepaliveTimer?.cancel();
    _natKeepaliveTimer = null;
    await _sockSub?.cancel();
    _sockSub = null;
    _udp?.close();
    _udp = null;
    if (_pendingHandshake != null && !_pendingHandshake!.isCompleted) {
      _pendingHandshake!.complete(null);
    }
    _pendingHandshake = null;
    _onEspCallback = null;
  }

  Future<Uint8List?> _sendAndRecvWithRetry(Uint8List pkt, {int retries = 1, required Duration timeout}) async {
    final sock = _udp;
    final addr = _epdgAddr;
    if (sock == null || addr == null) return null;
    final wire = _natT ? Uint8List.fromList([0, 0, 0, 0, ...pkt]) : pkt;
    for (int attempt = 0; attempt <= retries; attempt++) {
      final comp = Completer<Uint8List?>();
      _pendingHandshake = comp;
      sock.send(wire, addr, _port);
      final resp = await comp.future.timeout(timeout, onTimeout: () => null);
      if (identical(_pendingHandshake, comp)) _pendingHandshake = null;
      if (resp != null) return resp;
    }
    return null;
  }

  static String _buildNai(SimCardInfo card, CarrierPreset preset) {
    final mnc3 = card.mnc.padLeft(3, '0');
    final tpl = (preset.raw['localIdentifier'] ?? '').toString().trim();
    if (tpl.isNotEmpty) {
      return tpl
          .replaceAll(r'$imsi', card.imsi)
          .replaceAll(r'$mnc', mnc3)
          .replaceAll(r'$mcc', card.mcc);
    }
    return '0${card.imsi}@nai.epc.mnc$mnc3.mcc${card.mcc}.3gppnetwork.org';
  }

  static List<int> _mergePcscfAttrs(dynamic rawAttrs) {
    final set = <int>{};
    if (rawAttrs is List) {
      for (final item in rawAttrs) {
        if (item is num) set.add(item.toInt());
      }
    }
    set.addAll(const [21, 20, 16384, 16386]);
    return set.toList();
  }

  static List<int> _orderedEncBits(dynamic raw) {
    final out = <int>[];
    if (raw is List) {
      for (final e in raw) {
        final s = e.toString().toLowerCase();
        if (s.contains('256') && !out.contains(256)) out.add(256);
        if (s.contains('128') && !out.contains(128)) out.add(128);
      }
    }
    if (!out.contains(256)) out.add(256);
    if (!out.contains(128)) out.add(128);
    return out;
  }

  static List<int> _orderedPrfIds(dynamic raw) {
    final out = <int>[];
    if (raw is List) {
      for (final e in raw) {
        final s = e.toString().toLowerCase();
        if (s.contains('512') && !out.contains(7)) out.add(7);
        if (s.contains('256') && !out.contains(5)) out.add(5);
        if (s.contains('sha1') && !out.contains(2)) out.add(2);
      }
    }
    for (final d in const [5, 7, 2]) {
      if (!out.contains(d)) out.add(d);
    }
    return out;
  }

  static List<int> _orderedIntegIds(dynamic raw) {
    final out = <int>[];
    if (raw is List) {
      for (final e in raw) {
        final s = e.toString().toLowerCase();
        if (s.contains('512') && !out.contains(14)) out.add(14);
        if (s.contains('256') && !out.contains(12)) out.add(12);
        if (s.contains('sha1') && !out.contains(2)) out.add(2);
      }
    }
    for (final d in const [12, 14, 2]) {
      if (!out.contains(d)) out.add(d);
    }
    return out;
  }

  static List<int> _orderedDhGroups(dynamic raw) {
    final out = <int>[];
    if (raw is List) {
      for (final e in raw) {
        final s = e.toString().toLowerCase();
        if (s.contains('2048') && !out.contains(14)) out.add(14);
        if (s.contains('1024') && !out.contains(2)) out.add(2);
      }
    }
    if (!out.contains(14)) out.add(14);
    if (!out.contains(2)) out.add(2);
    return out;
  }

  static int _prfIdToCngAlg(int prfId) {
    if (prfId == 7) return 4; // SHA-512
    if (prfId == 2) return 2; // SHA-1
    return 3; // SHA-256 (5)
  }

  static int _integIdToCngAlg(int integId) {
    if (integId == 14) return 4; // HMAC_SHA2_512_256
    if (integId == 2) return 2; // HMAC_SHA1_96
    return 3; // HMAC_SHA2_256_128 (12)
  }

  static int _cngAlgHashBytes(int algId) {
    if (algId == 4) return 64;
    if (algId == 2) return 20;
    return 32;
  }

  static int _integIdToMacBytes(int integId) {
    if (integId == 14) return 32;
    if (integId == 2) return 12;
    return 16;
  }

  static String _algLabel(int cngAlgId) {
    if (cngAlgId == 4) return 'SHA-512';
    if (cngAlgId == 2) return 'SHA-1';
    return 'SHA-256';
  }

  Uint8List _buildIkeSaInit(
    Uint8List keData,
    Uint8List ni,
    InternetAddress remoteAddr,
    int localPort, {
    required int dhGroup,
    required List<int> encBitsOrder,
    required List<int> prfOrder,
    required List<int> integOrder,
    required List<int> dhOrder,
    Uint8List? cookie,
  }) {
    final sa = _buildSaProposal(
      protoId: 1,
      spi: const [],
      encBitsOrder: encBitsOrder,
      prfOrder: prfOrder,
      integOrder: integOrder,
      dhOrder: dhOrder,
      includeEsn: false,
    );
    final ke = Uint8List.fromList([(dhGroup >> 8) & 0xFF, dhGroup & 0xFF, 0x00, 0x00, ...keData]);
    final localIpBytes = remoteAddr.type == InternetAddressType.IPv6 ? Uint8List(16) : Uint8List(4);
    final srcHash = _natDetectionHash(_spiI, _spiR, localIpBytes, localPort);
    final dstHash = _natDetectionHash(_spiI, _spiR, remoteAddr.rawAddress, _port);
    final natSrc = Uint8List.fromList([0, 0, 0x40, 0x04, ...srcHash]);
    final natDst = Uint8List.fromList([0, 0, 0x40, 0x05, ...dstHash]);

    final body = BytesBuilder();
    int firstPayload = _pSa;
    if (cookie != null && cookie.isNotEmpty) {
      firstPayload = _pNotify;
      final cookieBody = Uint8List.fromList([0, 0, 0x40, 0x06, ...cookie]);
      body.add(_buildPayload(_pSa, cookieBody));
    }
    body
      ..add(_buildPayload(_pKe, sa))
      ..add(_buildPayload(_pNonce, ke))
      ..add(_buildPayload(_pNotify, ni))
      ..add(_buildPayload(_pNotify, natSrc))
      ..add(_buildPayload(_pNone, natDst));
    return _buildIkeHeader(firstPayload, 34, 0x08, 0, body.toBytes());
  }

  Uint8List _natDetectionHash(Uint8List spiI, Uint8List spiR, Uint8List ipBytes, int port) {
    final b = BytesBuilder()
      ..add(spiI)
      ..add(spiR)
      ..add(ipBytes)
      ..addByte((port >> 8) & 0xFF)
      ..addByte(port & 0xFF);
    return SimerFfi.instance.hash(2, b.toBytes()); // SHA-1 (20 bytes)
  }

  Uint8List _buildSaProposal({
    required int protoId,
    required List<int> spi,
    required List<int> encBitsOrder,
    required List<int> prfOrder,
    required List<int> integOrder,
    required List<int> dhOrder,
    required bool includeEsn,
  }) {
    final transforms = <Uint8List>[];
    for (final bits in encBitsOrder) {
      transforms.add(Uint8List.fromList([3, 0, 0, 12, 1, 0, 0, 12, 0x80, 0x0E, (bits >> 8) & 0xFF, bits & 0xFF]));
    }
    for (final prf in prfOrder) {
      transforms.add(Uint8List.fromList([3, 0, 0, 8, 2, 0, 0, prf]));
    }
    for (final integ in integOrder) {
      transforms.add(Uint8List.fromList([3, 0, 0, 8, 3, 0, 0, integ]));
    }
    for (final dh in dhOrder) {
      transforms.add(Uint8List.fromList([3, 0, 0, 8, 4, 0, 0, dh]));
    }
    if (includeEsn) {
      transforms.add(Uint8List.fromList([3, 0, 0, 8, 5, 0, 0, 0]));
    }
    // Last transform must have first byte = 0
    if (transforms.isNotEmpty) {
      transforms.last[0] = 0;
    }

    final transBytes = BytesBuilder();
    for (final t in transforms) {
      transBytes.add(t);
    }
    final tRaw = transBytes.toBytes();
    final propLen = 8 + spi.length + tRaw.length;
    return Uint8List.fromList([
      0, 0, (propLen >> 8) & 0xFF, propLen & 0xFF,
      1, protoId, spi.length, transforms.length,
      ...spi,
      ...tRaw,
    ]);
  }

  ({int encBits, int prfId, int integId, int spiOut}) _parseChosenSaTransforms(
    Uint8List saBody, {
    required bool isChild,
  }) {
    int encBits = 256;
    int prfId = 5;
    int integId = 12;
    int spiOut = 0;
    if (saBody.length < 8) {
      return (encBits: encBits, prfId: prfId, integId: integId, spiOut: spiOut);
    }
    final spiSize = saBody[6];
    final numTransforms = saBody[7];
    if (isChild && spiSize == 4 && saBody.length >= 12) {
      spiOut = ByteData.sublistView(saBody, 8, 12).getUint32(0);
    }
    int off = 8 + spiSize;
    for (int i = 0; i < numTransforms && off + 8 <= saBody.length; i++) {
      final tLen = (saBody[off + 2] << 8) | saBody[off + 3];
      if (tLen < 8 || off + tLen > saBody.length) break;
      final tType = saBody[off + 4];
      final tId = (saBody[off + 6] << 8) | saBody[off + 7];
      if (tType == 1 && tId == 12 && tLen >= 12) {
        final attrType = ((saBody[off + 8] << 8) | saBody[off + 9]) & 0x7FFF;
        if (attrType == 14) {
          encBits = (saBody[off + 10] << 8) | saBody[off + 11];
        }
      } else if (tType == 2) {
        prfId = tId;
      } else if (tType == 3) {
        integId = tId;
      }
      off += tLen;
    }
    return (encBits: encBits, prfId: prfId, integId: integId, spiOut: spiOut);
  }

  Uint8List _buildIkeAuth1({
    required Uint8List idBody,
    required String apn,
    required Uint8List spiIn,
    required String ipType,
    required List<int> pcscfAttrs,
    required List<int> encOrder,
    required List<int> integOrder,
  }) {
    final idrBody = Uint8List.fromList([2, 0, 0, 0, ...utf8.encode(apn)]); // ID_FQDN
    final cpAttrs = BytesBuilder();
    if (ipType == 'ipv4' || ipType == 'ipv4v6') {
      cpAttrs.add([0, 1, 0, 0]); // INTERNAL_IP4_ADDRESS
    }
    if (ipType == 'ipv6' || ipType == 'ipv4v6') {
      cpAttrs.add([0, 8, 0, 0]); // INTERNAL_IP6_ADDRESS
    }
    for (final a in pcscfAttrs) {
      cpAttrs.add([(a >> 8) & 0x7F, a & 0xFF, 0, 0]);
    }
    final cpBody = Uint8List.fromList([1, 0, 0, 0, ...cpAttrs.toBytes()]);

    final sa2 = _buildSaProposal(
      protoId: 3, // ESP
      spi: spiIn,
      encBitsOrder: encOrder,
      prfOrder: const [],
      integOrder: integOrder,
      dhOrder: const [],
      includeEsn: true,
    );

    final tsEntries = BytesBuilder();
    int tsCount = 0;
    if (ipType == 'ipv4' || ipType == 'ipv4v6') {
      tsEntries.add([7, 0, 0, 16, 0, 0, 0xFF, 0xFF, 0, 0, 0, 0, 255, 255, 255, 255]);
      tsCount++;
    }
    if (ipType == 'ipv6' || ipType == 'ipv4v6') {
      tsEntries.add([
        8, 0, 0, 40, 0, 0, 0xFF, 0xFF,
        ...List.filled(16, 0x00),
        ...List.filled(16, 0xFF),
      ]);
      tsCount++;
    }
    if (tsCount == 0) {
      tsEntries.add([7, 0, 0, 16, 0, 0, 0xFF, 0xFF, 0, 0, 0, 0, 255, 255, 255, 255]);
      tsCount = 1;
    }
    final ts = Uint8List.fromList([tsCount, 0, 0, 0, ...tsEntries.toBytes()]);

    return Uint8List.fromList([
      ..._buildPayload(_pIdr, idBody),
      ..._buildPayload(_pCp, idrBody),
      ..._buildPayload(_pSa, cpBody),
      ..._buildPayload(_pTsi, sa2),
      ..._buildPayload(_pTsr, ts),
      ..._buildPayload(_pNone, ts),
    ]);
  }

  Uint8List _wrapEncryptedIke(
    int innerFirstPayload,
    int msgId,
    Uint8List plain,
    Uint8List encKey,
    Uint8List intKey,
    int hmacAlgId,
    int macBytes, {
    int flags = 0x08,
  }) {
    final ffi = SimerFfi.instance;
    final iv = ffi.randomBytes(16);
    final rem = (plain.length + 1) % 16;
    final padBytes = (16 - rem) % 16;
    final padded = Uint8List(plain.length + padBytes + 1);
    padded.setAll(0, plain);
    padded[padded.length - 1] = padBytes;
    final ct = ffi.aesCbc(encrypt: true, key: encKey, iv16: iv, input: padded);
    final skBody = Uint8List.fromList([...iv, ...ct, ...Uint8List(macBytes)]);
    final skPayload = _buildPayload(innerFirstPayload, skBody);
    final pkt = _buildIkeHeader(_pSk, 35, flags, msgId, skPayload);
    final mac = ffi.hmac(hmacAlgId, intKey, Uint8List.fromList(pkt.sublist(0, pkt.length - macBytes)));
    pkt.setRange(pkt.length - macBytes, pkt.length, mac.sublist(0, macBytes));
    return pkt;
  }

  ({int firstPayload, Uint8List body}) _unwrapEncryptedIke(Uint8List pkt, Uint8List encKey, int macBytes) {
    if (pkt.length < 32) {
      throw StateError('IKE 响应过短 (${pkt.length}B)');
    }
    final outerNext = pkt[16];
    if (outerNext != _pSk) {
      final pays = _parseAllPayloads(pkt);
      final n = pays[_pNotify]?.firstOrNull;
      if (n != null && n.length >= 4) {
        final nType = (n[2] << 8) | n[3];
        throw StateError('IKE 对端返回未加密 Notify($nType), len=${pkt.length}');
      }
      throw StateError('IKE 对端返回未加密载荷 next=$outerNext, keys=${pays.keys.toList()}');
    }
    final ffi = SimerFfi.instance;
    final first = pkt[28];
    final skTotalLen = (pkt[30] << 8) | pkt[31];
    final iv = Uint8List.fromList(pkt.sublist(32, 48));
    final ctEnd = (28 + skTotalLen - macBytes).clamp(48, pkt.length);
    final ct = Uint8List.fromList(pkt.sublist(48, ctEnd));
    if (ct.isEmpty || ct.length % 16 != 0) {
      throw StateError('IKE SK 密文长度异常: pkt=${pkt.length}, skLen=$skTotalLen, mac=$macBytes, ct=${ct.length}');
    }
    final plain = ffi.aesCbc(encrypt: false, key: encKey, iv16: iv, input: ct);
    final padLen = (plain.isNotEmpty ? plain.last : 0) + 1;
    final bodyLen = (plain.length - padLen).clamp(0, plain.length);
    return (firstPayload: first, body: Uint8List.fromList(plain.sublist(0, bodyLen)));
  }

  Uint8List _buildIkeHeader(int nextPayload, int exchangeType, int flags, int msgId, Uint8List body) {
    final total = 28 + body.length;
    final hdr = ByteData(28);
    final out = Uint8List(total);
    out.setRange(0, 8, _spiI);
    out.setRange(8, 16, _spiR);
    hdr.setUint8(16, nextPayload);
    hdr.setUint8(17, 0x20); // IKEv2
    hdr.setUint8(18, exchangeType);
    hdr.setUint8(19, flags);
    hdr.setUint32(20, msgId);
    hdr.setUint32(24, total);
    out.setRange(16, 28, hdr.buffer.asUint8List(16, 12));
    out.setRange(28, total, body);
    return out;
  }

  Uint8List _buildPayload(int nextPayload, Uint8List body) {
    final len = 4 + body.length;
    return Uint8List.fromList([nextPayload, 0, (len >> 8) & 0xFF, len & 0xFF, ...body]);
  }

  Map<int, List<Uint8List>> _parseAllPayloads(Uint8List pkt) =>
      _parseAllRawPayloadChain(pkt[16], Uint8List.fromList(pkt.sublist(28)));

  Map<int, List<Uint8List>> _parseAllRawPayloadChain(int nextType, Uint8List data) {
    final map = <int, List<Uint8List>>{};
    int cur = nextType;
    int off = 0;
    while (cur != 0 && off + 4 <= data.length) {
      final nxt = data[off];
      final len = (data[off + 2] << 8) | data[off + 3];
      if (len < 4 || off + len > data.length) break;
      map.putIfAbsent(cur, () => <Uint8List>[]).add(Uint8List.fromList(data.sublist(off + 4, off + len)));
      cur = nxt;
      off += len;
    }
    return map;
  }

  Map<int, Uint8List> _parseEapAkaAttrs(Uint8List data) {
    final map = <int, Uint8List>{};
    int off = 0;
    while (off + 2 <= data.length) {
      final t = data[off];
      final words = data[off + 1];
      final bytes = words * 4;
      if (bytes < 4 || off + bytes > data.length) break;
      map[t] = Uint8List.fromList(data.sublist(off + 2, off + bytes));
      off += bytes;
    }
    return map;
  }

  /// RFC 4187 Section 7 / FIPS 186-2 Change Notice 1 PRF for EAP-AKA (raw SHA-1 G(t,c) compression).
  static Uint8List eapAkaPrf(Uint8List mk, int len) => _eapPrf(mk, len);

  static Uint8List _eapPrf(Uint8List mk, int len) {
    final xkey = Uint8List(20);
    for (int i = 0; i < 20 && i < mk.length; i++) {
      xkey[i] = mk[i];
    }
    final out = BytesBuilder();
    while (out.length < len) {
      for (int inner = 0; inner < 2 && out.length < len; inner++) {
        final block = Uint8List(64);
        block.setRange(0, 20, xkey);
        final w = _sha1CompressBlock(block);
        out.add(w);
        // xkey = (1 + xkey + w) mod 2^160
        int carry = 1;
        for (int i = 19; i >= 0; i--) {
          final sum = xkey[i] + w[i] + carry;
          xkey[i] = sum & 0xFF;
          carry = sum >> 8;
        }
      }
    }
    return Uint8List.fromList(out.toBytes().sublist(0, len));
  }

  static Uint8List _sha1CompressBlock(Uint8List block64) {
    final w = Uint32List(80);
    final bd = ByteData.sublistView(block64);
    for (int i = 0; i < 16; i++) {
      w[i] = bd.getUint32(i * 4, Endian.big);
    }
    for (int i = 16; i < 80; i++) {
      final v = w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16];
      w[i] = ((v << 1) | (v >>> 31)) & 0xFFFFFFFF;
    }
    int a = 0x67452301;
    int b = 0xEFCDAB89;
    int c = 0x98BADCFE;
    int d = 0x10325476;
    int e = 0xC3D2E1F0;
    for (int i = 0; i < 80; i++) {
      int f, k;
      if (i < 20) {
        f = (b & c) | ((~b & 0xFFFFFFFF) & d);
        k = 0x5A827999;
      } else if (i < 40) {
        f = b ^ c ^ d;
        k = 0x6ED9EBA1;
      } else if (i < 60) {
        f = (b & c) | (b & d) | (c & d);
        k = 0x8F1BBCDC;
      } else {
        f = b ^ c ^ d;
        k = 0xCA62C1D6;
      }
      final rotA = ((a << 5) | (a >>> 27)) & 0xFFFFFFFF;
      final temp = (rotA + f + e + k + w[i]) & 0xFFFFFFFF;
      e = d;
      d = c;
      c = ((b << 30) | (b >>> 2)) & 0xFFFFFFFF;
      b = a;
      a = temp;
    }
    final res = ByteData(20);
    res.setUint32(0, (0x67452301 + a) & 0xFFFFFFFF, Endian.big);
    res.setUint32(4, (0xEFCDAB89 + b) & 0xFFFFFFFF, Endian.big);
    res.setUint32(8, (0x98BADCFE + c) & 0xFFFFFFFF, Endian.big);
    res.setUint32(12, (0x10325476 + d) & 0xFFFFFFFF, Endian.big);
    res.setUint32(16, (0xC3D2E1F0 + e) & 0xFFFFFFFF, Endian.big);
    return res.buffer.asUint8List();
  }

  Uint8List _buildEapAkaIdentityResponse(int id, String nai) {
    final idBytes = utf8.encode(nai);
    final words = (4 + idBytes.length + 3) ~/ 4;
    final idAttr = Uint8List(words * 4);
    idAttr[0] = 14; // AT_IDENTITY
    idAttr[1] = words;
    idAttr[2] = (idBytes.length >> 8) & 0xFF;
    idAttr[3] = idBytes.length & 0xFF;
    idAttr.setRange(4, 4 + idBytes.length, idBytes);

    final total = 8 + idAttr.length;
    final pkt = Uint8List(total);
    pkt[0] = 2; // Response
    pkt[1] = id;
    pkt[2] = (total >> 8) & 0xFF;
    pkt[3] = total & 0xFF;
    pkt[4] = 23; // EAP-AKA
    pkt[5] = 5; // AKA-Identity
    pkt.setRange(8, total, idAttr);
    return pkt;
  }

  Uint8List _buildEapAkaSyncFailure(int id, Uint8List auts) {
    final autsAttrWords = ((2 + auts.length + 3) ~/ 4);
    final autsAttr = Uint8List(autsAttrWords * 4);
    autsAttr[0] = 4; // AT_AUTS
    autsAttr[1] = autsAttrWords;
    autsAttr.setRange(2, 2 + auts.length, auts);
    final total = 8 + autsAttr.length;
    final pkt = Uint8List(total);
    pkt[0] = 2; // Response
    pkt[1] = id;
    pkt[2] = (total >> 8) & 0xFF;
    pkt[3] = total & 0xFF;
    pkt[4] = 23; // EAP-AKA
    pkt[5] = 4; // AKA-Synchronization-Failure
    pkt.setRange(8, total, autsAttr);
    return pkt;
  }

  Uint8List _buildEapAkaChallengeResponse(
    int id,
    Uint8List res,
    Uint8List kAut, {
    Uint8List? serverCheckcode,
  }) {
    final resAttrLenWords = ((4 + res.length + 3) ~/ 4);
    final resAttr = Uint8List(resAttrLenWords * 4);
    resAttr[0] = 3; // AT_RES
    resAttr[1] = resAttrLenWords;
    final resBits = res.length * 8;
    resAttr[2] = (resBits >> 8) & 0xFF;
    resAttr[3] = resBits & 0xFF;
    resAttr.setRange(4, 4 + res.length, res);

    Uint8List checkAttr = Uint8List(0);
    if (serverCheckcode != null && serverCheckcode.length >= 2) {
      final words = (2 + serverCheckcode.length + 3) ~/ 4;
      checkAttr = Uint8List(words * 4);
      checkAttr[0] = 134; // AT_CHECKCODE
      checkAttr[1] = words;
      checkAttr.setRange(2, 2 + serverCheckcode.length, serverCheckcode);
    }

    final macAttr = Uint8List(20);
    macAttr[0] = 11; // AT_MAC
    macAttr[1] = 5;

    final total = 8 + resAttr.length + checkAttr.length + macAttr.length;
    final pkt = Uint8List(total);
    pkt[0] = 2; // Response
    pkt[1] = id;
    pkt[2] = (total >> 8) & 0xFF;
    pkt[3] = total & 0xFF;
    pkt[4] = 23; // EAP-AKA
    pkt[5] = 1; // AKA-Challenge
    int pos = 8;
    pkt.setRange(pos, pos + resAttr.length, resAttr);
    pos += resAttr.length;
    if (checkAttr.isNotEmpty) {
      pkt.setRange(pos, pos + checkAttr.length, checkAttr);
      pos += checkAttr.length;
    }
    pkt.setRange(pos, total, macAttr);

    final mac = SimerFfi.instance.hmac(2, kAut, pkt).sublist(0, 16);
    pkt.setRange(total - 16, total, mac);
    return pkt;
  }

  static String _formatIpv6(List<int> b) =>
      InternetAddress.fromRawAddress(Uint8List.fromList(b.sublist(0, 16))).address;
}
