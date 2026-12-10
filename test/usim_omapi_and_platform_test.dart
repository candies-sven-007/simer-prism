import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simer_windows/core/app_paths.dart';
import 'package:simer_windows/core/models.dart';
import 'package:simer_windows/native/simer_platform.dart';
import 'package:simer_windows/vowifi/usim_reader.dart';
import 'package:simer_windows/vowifi/vowifi_controller.dart';

/// Mock smartcard transport recording every APDU and channel operation.
class _MockOmapiTransport implements SimerCardTransport {
  final bool denyWithSecurityException;
  final bool denyViaPlatformException;
  final int assignedChannel;
  final bool iccid2fe2Present;

  int openReaderCalls = 0;
  int closeReaderCalls = 0;
  int openChannelCalls = 0;
  int closeChannelCalls = 0;
  int resetCardCalls = 0;

  final List<String> openedAids = [];
  final List<String> sentApdus = [];

  String? _selectedFile;
  final Uint8List? authResponse;

  _MockOmapiTransport({
    this.denyWithSecurityException = false,
    this.denyViaPlatformException = false,
    this.assignedChannel = 1,
    this.iccid2fe2Present = false,
    this.authResponse,
  });

  @override
  Future<int> openReader(String readerName) async {
    openReaderCalls++;
    return 101;
  }

  @override
  Future<void> closeReader(int handle) async {
    closeReaderCalls++;
  }

  @override
  Future<String> getAtr(int handle) async => '3B9F96801FC78031E073FE211B6573746B2E6D65';

  @override
  Future<int> openChannel(int handle, String aidHex) async {
    openChannelCalls++;
    openedAids.add(aidHex.toUpperCase());
    if (denyWithSecurityException) {
      throw const UsimAccessDeniedException('OMAPI_SECURITY_DENIED', 'Mock OMAPI SecurityException');
    }
    if (denyViaPlatformException) {
      throw PlatformException(code: 'OMAPI_SECURITY_DENIED', message: 'Regular SIM without ARA-M');
    }
    if (aidHex.toUpperCase() == 'A0000000871002') {
      return assignedChannel;
    }
    return -1;
  }

  @override
  Future<void> closeChannel(int handle, int channel) async {
    closeChannelCalls++;
  }

  @override
  Future<String?> transmit(int handle, String apduHex, {int channel = 0}) async {
    final up = apduHex.toUpperCase();
    sentApdus.add(up);

    // SELECT by File ID: <CLA>A400..02<FID>
    if (up.length >= 14 && up.substring(2, 4) == 'A4') {
      final fid = up.substring(10, 14);
      if (fid == '2FE2' && !iccid2fe2Present) {
        return '6A82';
      }
      _selectedFile = fid;
      return '9000';
    }

    // READ BINARY: <CLA>B00000<Le>
    if (up.length >= 10 && up.substring(2, 4) == 'B0') {
      switch (_selectedFile) {
        case '6F07':
          // IMSI = 262021234567890
          return '0829262021436587099000';
        case '6FAD':
          // EF_AD: MNC length = 2
          return '000000029000';
        case '6F46':
          // EF_SPN: "Vodafone"
          return '00566F6461666F6E65FFFFFFFFFFFFFFFF9000';
        default:
          return '6A82';
      }
    }

    // READ RECORD: <CLA>B20104<Le>
    if (up.length >= 10 && up.substring(2, 4) == 'B2') {
      if (_selectedFile == '6F40') {
        // 32-byte EF_MSISDN record decoding to +491721234567
        return 'FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF'
            '0791947112325476FFFFFFFFFFFF9000';
      }
      if (_selectedFile == '6F42') {
        return '6A82';
      }
    }

    // AUTHENTICATE: <CLA>88008122...
    if (up.length >= 10 && up.substring(2, 4) == '88') {
      if (authResponse != null) {
        return authResponse!.map((b) => b.toRadixString(16).padLeft(2, '0')).join().toUpperCase();
      }
      return 'DB040102030404AABBCCDD04112233449000';
    }

    return '6A82';
  }

  @override
  Future<int> resetCard(String readerName) async {
    resetCardCalls++;
    return 0;
  }
}

/// Mock [SimerPlatform] recording lifecycle order for concurrent eSIM switch verification.
class _RecordingPlatform extends SimerPlatform {
  final List<String> events = [];
  final _MockOmapiTransport mockTransport;
  bool _enabled = false;

  _RecordingPlatform(this.mockTransport)
      : super(cardTransport: mockTransport, forceAndroid: true);

  @override
  Future<void> init() async {}

  @override
  Future<List<Map<String, dynamic>>> listReaders() async => [
        {'id': 'SIM2', 'state': 'present', 'atr': '3B9F'},
      ];

  @override
  Future<Map<String, dynamic>> lpacChipInfo(String readerName, {String isdrAidHex = ''}) async => {
        'ok': true,
        'eid': '89049032005008882600012345678901',
        'isdrAid': 'A0000005591010FFFFFFFF8900000100',
      };

  @override
  Future<Map<String, dynamic>> lpacListProfiles(String readerName, {String isdrAidHex = ''}) async {
    events.add('lpacListProfiles(enabled=$_enabled)');
    return {
      'ok': true,
      'profiles': [
        {
          'iccid': '89492026256017416174',
          'isdpAid': 'A0000005591010FFFFFFFF8900000100',
          'state': _enabled ? 'enabled' : 'disabled',
          'profileClass': 'operational',
          'nickname': 'Vodafone DE',
          'provider': 'Vodafone',
          'name': 'Vodafone eSIM',
        },
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> lpacListNotifications(String readerName, {String isdrAidHex = ''}) async => {
        'ok': true,
        'notifications': const [],
      };

  @override
  Future<Map<String, dynamic>> lpacEnableProfile(
    String readerName,
    String iccid, {
    String isdrAidHex = '',
    bool refresh = true,
  }) async {
    events.add('lpacEnableProfile($iccid, cachedAid=${UsimReader.cachedUsimAid})');
    _enabled = true;
    return {'ok': true};
  }

  @override
  Future<int> resetCard(String readerName) async {
    events.add('resetCard($readerName)');
    return super.resetCard(readerName);
  }

  @override
  Future<void> stopForegroundService() async {
    events.add('stopForegroundService');
  }
}

void main() {
  late Directory tmpDir;

  setUp(() {
    tmpDir = Directory.systemTemp.createTempSync('simer_omapi_test_');
    AppPaths.setBaseDir(tmpDir);
    UsimReader.clearCachedAid();
  });

  tearDown(() {
    SimerPlatform.resetInstance();
    if (tmpDir.existsSync()) {
      tmpDir.deleteSync(recursive: true);
    }
  });

  group('UsimReader logicalChannelOnly (Android OMAPI Option 1B)', () {
    test('never sends MF 3F00 or EF_DIR 2F00, encodes CLA ch=1, parses IMSI/PLMN/MSISDN, uses fallbackIccid',
        () async {
      final mock = _MockOmapiTransport(assignedChannel: 1, iccid2fe2Present: false);
      final info = await UsimReader.readCard(
        'SIM2',
        logicalChannelOnly: true,
        fallbackIccid: '89492026256017416174',
        transport: mock,
      );

      expect(info, isNotNull);
      expect(mock.openedAids, contains('A0000000871002'));

      for (final apdu in mock.sentApdus) {
        expect(apdu, isNot(contains('3F00')), reason: 'MF 3F00 must never be sent in OMAPI logicalChannelOnly mode');
        expect(apdu, isNot(contains('2F00')), reason: 'EF_DIR 2F00 must never be sent in OMAPI logicalChannelOnly mode');
        expect(apdu.startsWith('01'), isTrue, reason: 'Expected CLA=01 for logical channel 1, got $apdu');
      }

      expect(info!.imsi, equals('262021234567890'));
      expect(info.mcc, equals('262'));
      expect(info.mnc, equals('02'));
      expect(info.plmn, equals('26202'));
      expect(info.msisdn, equals('+491721234567'));
      expect(info.spn, equals('Vodafone'));
      expect(info.iccid, equals('89492026256017416174'));

      expect(mock.closeChannelCalls, equals(1));
      expect(mock.closeReaderCalls, equals(1));
    });

    test('authenticate in logicalChannelOnly mode encodes CLA=01 on INS 88 and parses 0xDB RES/CK/IK',
        () async {
      final mock = _MockOmapiTransport(assignedChannel: 1);
      final rand = Uint8List.fromList(List.filled(16, 0x11));
      final autn = Uint8List.fromList(List.filled(16, 0x22));

      final auth = await UsimReader.authenticate(
        'SIM2',
        rand,
        autn,
        logicalChannelOnly: true,
        transport: mock,
      );

      expect(auth, isNotNull);
      expect(auth!.success, isTrue);
      expect(auth.resync, isFalse);
      expect(auth.res, equals(Uint8List.fromList([0x01, 0x02, 0x03, 0x04])));
      expect(auth.ck, equals(Uint8List.fromList([0xAA, 0xBB, 0xCC, 0xDD])));
      expect(auth.ik, equals(Uint8List.fromList([0x11, 0x22, 0x33, 0x44])));
      expect(mock.sentApdus.any((a) => a.startsWith('018800812210')), isTrue);
      expect(mock.closeChannelCalls, equals(1));
      expect(mock.closeReaderCalls, equals(1));
    });

    test('OMAPI SecurityException closes reader cleanly and throws UsimAccessDeniedException',
        () async {
      for (final viaPlatform in const [false, true]) {
        final mock = _MockOmapiTransport(
          denyWithSecurityException: !viaPlatform,
          denyViaPlatformException: viaPlatform,
        );

        await expectLater(
          UsimReader.readCard('SIM1', logicalChannelOnly: true, transport: mock),
          throwsA(
            isA<UsimAccessDeniedException>()
                .having((e) => e.code, 'code', equals('OMAPI_SECURITY_DENIED')),
          ),
        );

        expect(mock.openReaderCalls, equals(1));
        expect(mock.closeReaderCalls, equals(1));
        expect(mock.sentApdus, isEmpty);
      }
    });
  });

  group('SimerPlatform hardware lock, reader classification & Vo-WiFi concurrent switch', () {
    test('isOmapiReader accurately separates OMAPI slots from USB CCID and Windows PC/SC readers', () {
      final plat = SimerPlatform(forceAndroid: true);
      expect(plat.isOmapiReader('SIM1'), isTrue);
      expect(plat.isOmapiReader('SIM2'), isTrue);
      expect(plat.isOmapiReader('UICC1'), isTrue);
      expect(plat.isOmapiReader('OMAPI:SIM2'), isTrue);
      expect(plat.isOmapiReader('USB:/dev/bus/usb/001/002'), isFalse);
      expect(plat.isOmapiReader('Alcorlink USB Smart Card Reader 0'), isFalse);
    });

    test('withHardwareLock serializes concurrent operations and permits safe re-entrant calls',
        () async {
      final plat = SimerPlatform(forceAndroid: true);
      final trace = <String>[];

      final f1 = plat.withHardwareLock(() async {
        trace.add('t1_start');
        await plat.withHardwareLock(() async {
          trace.add('t1_nested');
        });
        await Future<void>.delayed(const Duration(milliseconds: 30));
        trace.add('t1_end');
      });

      final f2 = plat.withHardwareLock(() async {
        trace.add('t2_start');
        trace.add('t2_end');
      });

      await Future.wait([f1, f2]);
      expect(trace, equals(['t1_start', 't1_nested', 't1_end', 't2_start', 't2_end']));
    });

    test('switchEsimProfile disconnects active Vo-WiFi, clears cached AID, cold-resets card, and reloads profiles',
        skip: !Platform.isWindows
            ? 'requires simer_core.dll (Windows only)'
            : false,
        () async {
      final mockTxp = _MockOmapiTransport(assignedChannel: 1);
      final plat = _RecordingPlatform(mockTxp);
      SimerPlatform.setTestInstance(plat);

      final ctrl = VoWiFiController(platform: plat);
      ctrl.selectedReader = 'SIM2';
      ctrl.voWiFiStage = VoWiFiStage.registered;
      ctrl.voWiFiStep = 6;

      await UsimReader.readCard('SIM2', logicalChannelOnly: true, transport: mockTxp);
      expect(UsimReader.cachedUsimAid, isNotNull);

      final res = await ctrl.switchEsimProfile(
        '89492026256017416174',
        enable: true,
        settleDelay: Duration.zero,
      );

      expect(res['ok'], isTrue);
      expect(ctrl.voWiFiStage, equals(VoWiFiStage.idle));
      expect(mockTxp.resetCardCalls, equals(1));
      expect(ctrl.profiles.length, equals(1));
      expect(ctrl.profiles.first.isEnabled, isTrue);

      final idxDisconnect = plat.events.indexOf('stopForegroundService');
      final idxEnable = plat.events.indexWhere((e) => e.startsWith('lpacEnableProfile'));
      final idxReset = plat.events.indexOf('resetCard(SIM2)');
      final idxReload = plat.events.indexOf('lpacListProfiles(enabled=true)');

      expect(idxDisconnect, greaterThanOrEqualTo(0));
      expect(idxEnable, greaterThan(idxDisconnect));
      expect(plat.events[idxEnable], contains('cachedAid=null'));
      expect(idxReset, greaterThan(idxEnable));
      expect(idxReload, greaterThan(idxReset));
    });

    test('VoWiFiController surfaces OMAPI_SECURITY_DENIED gracefully without uncaught exception',
        () async {
      final mockTxp = _MockOmapiTransport(denyWithSecurityException: true);
      final plat = _RecordingPlatform(mockTxp);
      final ctrl = VoWiFiController(platform: plat);

      await ctrl.loadCardAndProfiles(readerName: 'SIM1');

      expect(ctrl.voWiFiStage, equals(VoWiFiStage.error));
      expect(ctrl.voWiFiStatusText, contains('OMAPI_SECURITY_DENIED'));
      expect(mockTxp.closeReaderCalls, equals(1));
    });
  });
}
