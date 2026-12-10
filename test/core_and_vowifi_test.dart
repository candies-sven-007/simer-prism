import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:simer_windows/core/app_paths.dart';
import 'package:simer_windows/core/models.dart';
import 'package:simer_windows/native/simer_ffi.dart';
import 'package:simer_windows/services/cloud_presets.dart';
import 'package:simer_windows/services/dial_guard.dart';
import 'package:simer_windows/vowifi/ikev2_engine.dart';
import 'package:simer_windows/vowifi/sip_engine.dart';
import 'package:simer_windows/vowifi/sms_pdu.dart';
import 'package:simer_windows/vowifi/virtual_net.dart';

void main() {
  late Directory tempDir;

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('simer_win_test_');
    AppPaths.setTestBaseDir(tempDir);
  });

  tearDownAll(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('1. SimerFfi loads simer_core.dll & CloudPresets imports .smr1 (734 presets) + live edge PLMN 23433', () async {
    final ffi = SimerFfi.instance;
    final readers = ffi.listReaders();
    expect(readers, isA<List<Map<String, dynamic>>>());

    final smr1 = File(r'C:\Users\11638\.gemini\antigravity\scratch\simhub-my-fork\dist\Simer_Offline_Presets.smr1');
    expect(smr1.existsSync(), isTrue);
    final imp = CloudPresetsService.importOfflinePack(smr1.readAsBytesSync());
    expect(imp.ok, isTrue);
    expect(imp.count, 734);

    final endpoints = ffi.shieldEndpoints();
    expect(endpoints.length, 3);
    final probe = await CloudPresetsService.testEndpoint(endpoints.first, plmn: '23433');
    expect(probe.ok, isTrue);
    expect(probe.status, 200);
    expect(probe.decryptedBytes, 2148);

    final dePreset = CarrierPreset.fromJson({
      'id': 'apple_vodafone_1and1_de',
      'bundleName': 'Vodafone_1and1_de',
      'plmn': '26202',
      'ipStack': 'ipv6',
      'maxUDPMessageSize': 1300,
    }, '26202');
    expect(dePreset.name, 'Vodafone DE');
    expect(dePreset.country, 'DE');
    expect(dePreset.ipType, 'ipv6');
    expect(dePreset.maxUdpBytes, 1300);
  });

  test('2. DialGuard blocks +86 mainland numbers and allows international numbers', () {
    expect(DialGuard.isChinaMainlandNumber('+8613800138000'), isTrue);
    expect(DialGuard.isChinaMainlandNumber('0086 138-0013-8000'), isTrue);
    expect(DialGuard.isChinaMainlandNumber('+86 10 12345678'), isTrue);
    expect(() => DialGuard.assertAllowed('+8613912345678'), throwsStateError);

    expect(DialGuard.isChinaMainlandNumber('+447942858170'), isFalse);
    expect(DialGuard.isChinaMainlandNumber('+60112345678'), isFalse);
    expect(DialGuard.isChinaMainlandNumber('+4915221471129'), isFalse);
    expect(DialGuard.isChinaMainlandNumber('+639171234567'), isFalse);
  });

  test('3. SmsPduCodec GSM-7/UCS-2 + RP-DATA/RP-ACK + 3-part UDH reassembly', () {
    final rpSubmit = SmsPduCodec.encodeRpSubmit(
      rpRef: 0x2A,
      smsc: '+447958879900',
      recipient: '+447942858170',
      text: 'Hello Simer!',
    );
    expect(rpSubmit[0], 0x00);
    expect(rpSubmit[1], 0x2A);

    final rpAck = SmsPduCodec.encodeRpAck(0x2A);
    expect(rpAck, equals([0x03, 0x2A]));

    DecodedSmsPdu? assembled;
    final reassembler = SmsConcatReassembler(onComplete: (p) => assembled = p);
    reassembler.addPart(const DecodedSmsPdu(rpRef: 1, smsc: '', sender: 'FACEBOOK', text: 'Part1-', refNum: 7, totalParts: 3, partSeq: 1));
    reassembler.addPart(const DecodedSmsPdu(rpRef: 2, smsc: '', sender: 'FACEBOOK', text: 'Part2-', refNum: 7, totalParts: 3, partSeq: 2));
    expect(assembled, isNull);
    reassembler.addPart(const DecodedSmsPdu(rpRef: 3, smsc: '', sender: 'FACEBOOK', text: 'Part3', refNum: 7, totalParts: 3, partSeq: 3));
    expect(assembled?.text, 'Part1-Part2-Part3');
    reassembler.dispose();
  });

  test('4. IkeV2 PRF+ & VirtualNet ESP wrap/unwrap + IPv6 1378B 2-fragment round-trip', () async {
    final ffi = SimerFfi.instance;
    final key = Uint8List.fromList(List.generate(32, (i) => i + 1));
    final prfOut = IkeV2Engine.prfPlus(3, key, Uint8List.fromList([1, 2, 3, 4]), 64);
    expect(prfOut.length, 64);

    final sentEsp = <Uint8List>[];
    final tunnel = IkeTunnelKeys(
      innerIp: '2a00:20:64e3:814c::1',
      pcscfIps: const ['2a01:8f0:400:522::5'],
      espSpiOut: 0x11223344,
      espSpiIn: 0x11223344,
      encKeyOut: key,
      intKeyOut: key,
      encKeyIn: key,
      intKeyIn: key,
      encAlgBits: 256,
      useSha256: true,
      spiI: ffi.randomBytes(8),
      spiR: ffi.randomBytes(8),
      skD: key,
      skAi: key,
      skAr: key,
      skEi: key,
      skEr: key,
    );
    final vnet = VirtualNet(keys: tunnel, onSendEsp: (pkt) async => sentEsp.add(pkt));

    // 1378-byte SIP payload -> IPv6 MTU 1280 -> 2 ESP fragments
    final sipPayload = Uint8List.fromList(List.filled(1378, 0x41));
    await vnet.sendUdp(srcPort: 5060, dstIp: '2a01:8f0:400:522::5', dstPort: 5060, payload: sipPayload, maxMtu: 1280);
    expect(sentEsp.length, 2);

    final dec0 = vnet.unwrapEsp(sentEsp[0]);
    final dec1 = vnet.unwrapEsp(sentEsp[1]);
    expect(dec0, isNotNull);
    expect(dec1, isNotNull);
    expect(dec0!.nextHeader, 41); // IPv6
    expect(dec0.payload[6], 44); // IPv6 Fragment Header

    // Test incoming IPv6 2-fragment reassembly
    Uint8List? reassembledUdp;
    vnet.onUdpPacket = (src, dst, payload) => reassembledUdp = payload;
    vnet.handleIncomingEsp(sentEsp[1]); // out-of-order 2nd fragment first
    expect(reassembledUdp, isNull);
    vnet.handleIncomingEsp(sentEsp[0]);
    expect(reassembledUdp, isNotNull);
    expect(reassembledUdp!.length, 1378);
  });

  test('5. RFC 4187 FIPS 186-2 EAP-AKA PRF & ePDG curated fallback / dead-IP filtering', () async {
    final mk = Uint8List.fromList(List.generate(20, (i) => i + 1));
    final keymat = IkeV2Engine.eapAkaPrf(mk, 160);
    expect(keymat.length, 160);
    // Deterministic repeat check
    expect(IkeV2Engine.eapAkaPrf(mk, 160), equals(keymat));

    final vodafoneAddrs = await CloudPresetsService.resolveEpdgAddresses(
      'epdg.epc.mnc002.mcc262.pub.3gppnetwork.org',
      presetIps: const ['139.7.117.170'], // known dead IP must be filtered
    );
    final strIps = vodafoneAddrs.map((a) => a.address).toList();
    expect(strIps.contains('139.7.117.170'), isFalse);
    expect(strIps.contains('139.7.117.169'), isTrue);
    expect(strIps.contains('139.7.117.168'), isTrue);
  });

  test('6. Preset selector selects generic apple_vodafone_de (SHA-512) over 1&1', () {
    final root = {
      'presets': [
        {
          'id': 'apple_vodafone_1and1_de',
          'bundleName': 'Vodafone_1and1_de',
          'plmn': '26202',
          'ikeIntegrity': ['sha256'],
          'pcscfAttrs': [],
        },
        {
          'id': 'apple_vodafone_de',
          'bundleName': 'Vodafone_de',
          'plmn': '26202',
          'ikeIntegrity': ['sha512'],
          'pcscfAttrs': [21],
        },
      ],
      'selectorRules': [
        {'plmn': '26202', 'presetID': 'apple_vodafone_1and1_de', 'generic': false, 'gid1Prefix': '11'},
        {'plmn': '26202', 'presetID': 'apple_vodafone_de', 'generic': true},
      ],
    };
    final chosen = CloudPresetsService.pickBestPresetForTest(root, '26202', iccid: '89492026256017416174');
    expect(chosen.id, 'apple_vodafone_de');
    expect(chosen.raw['ikeIntegrity'], ['sha512']);
    expect(chosen.raw['pcscfAttrs'], [21]);
  });

  test('7. Gm IPsec transport-mode ESP wrap/unwrap (aes-cbc/null + sha1/md5)', () {
    final ffi = SimerFfi.instance;
    final k32 = Uint8List.fromList(List.generate(32, (i) => i + 1));
    final ck = Uint8List.fromList(List.generate(16, (i) => i + 10));
    final ik = Uint8List.fromList(List.generate(16, (i) => i + 50));
    final tunnel = IkeTunnelKeys(
      innerIp: '2a00:20:64e3:814c::1',
      pcscfIps: const ['2a01:8f0:400:522::5'],
      espSpiOut: 1,
      espSpiIn: 2,
      encKeyOut: k32,
      intKeyOut: k32,
      encKeyIn: k32,
      intKeyIn: k32,
      encAlgBits: 256,
      useSha256: true,
      spiI: ffi.randomBytes(8),
      spiR: ffi.randomBytes(8),
      skD: k32,
      skAi: k32,
      skAr: k32,
      skEi: k32,
      skEr: k32,
    );
    final vnet = VirtualNet(keys: tunnel, onSendEsp: (_) async {});
    final sample = Uint8List.fromList('REGISTER sip:ims SIP/2.0\r\n\r\n'.codeUnits);

    for (final ealg in const ['aes-cbc', 'null']) {
      for (final alg in const ['hmac-sha-1-96', 'hmac-md5-96']) {
        vnet.enableGmIpsec(GmIpsecConfig(
          ealg: ealg,
          alg: alg,
          ck: ck,
          ik: ik,
          uePortC: 30001,
          uePortS: 30002,
          ueSpiC: 0x11112222,
          ueSpiS: 0x33334444,
          srvPortC: 6001,
          srvPortS: 6000,
          srvSpiC: 0x55556666,
          srvSpiS: 0x77778888,
        ));
        final wrapped = vnet.wrapGmEsp(sample, 17, 0x33334444, 1);
        final unwrapped = vnet.unwrapGmEsp(wrapped);
        expect(unwrapped, isNotNull);
        expect(unwrapped!.nextHeader, 17);
        expect(unwrapped.payload, equals(sample));
      }
    }
  });

  test('8. SipEngine AKAv1-MD5 Digest qop=auth and legacy no-qop', () {
    final res = Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]);
    final d1 = SipEngine.computeAkaDigest(
      username: '262022616412207@ims.mnc002.mcc262.3gppnetwork.org',
      realm: 'ims.mnc002.mcc262.3gppnetwork.org',
      nonce: 'YWJjZGVmZ2hpamtsbW5vcHFyc3R1dnd4eXowMTIzNDU=',
      method: 'REGISTER',
      uri: 'sip:ims.mnc002.mcc262.3gppnetwork.org',
      res: res,
      qop: 'auth',
      nc: '00000001',
      cnonce: '0123456789abcdef',
    );
    final d2 = SipEngine.computeAkaDigest(
      username: '262022616412207@ims.mnc002.mcc262.3gppnetwork.org',
      realm: 'ims.mnc002.mcc262.3gppnetwork.org',
      nonce: 'YWJjZGVmZ2hpamtsbW5vcHFyc3R1dnd4eXowMTIzNDU=',
      method: 'REGISTER',
      uri: 'sip:ims.mnc002.mcc262.3gppnetwork.org',
      res: res,
    );
    expect(d1.length, 32);
    expect(d2.length, 32);
    expect(d1, isNot(equals(d2)));
  });
}
