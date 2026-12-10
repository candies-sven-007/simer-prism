import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:simer_windows/core/models.dart';
import 'package:simer_windows/main.dart';
import 'package:simer_windows/services/country_data.dart';
import 'package:simer_windows/vowifi/vowifi_controller.dart';

void main() {
  test('SimerCountryData resolves all 8 real ICCIDs and official WebP flag assets exist', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await SimerCountryData.ensureLoaded();

    final expected = {
      '8985301024040036824': 'MO',
      '89492026256017416174': 'DE',
      '89940102186101963879': 'LK',
      '8985200014631690560': 'HK',
      '8937204017270921029': 'EE',
      '8944305293606906697': 'GB',
      '89634262247110801735': 'PH',
      '8938901260318151738': 'MK',
    };

    for (final entry in expected.entries) {
      final iso = SimerCountryData.isoFromIccid(entry.key);
      expect(iso, entry.value, reason: 'ICCID ${entry.key}');
      final flagFile = File('assets/flags/flag-${iso.toLowerCase()}.webp');
      expect(flagFile.existsSync(), isTrue, reason: 'Missing ${flagFile.path}');
    }
  });

  testWidgets('SimerApp renders landscape desktop (1140x740) without overflow and supports interactive switching', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1140, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final ctrl = VoWiFiController();
    addTearDown(ctrl.dispose);
    ctrl.seedPreviewState(
      readerName: 'Alcorlink USB Smart Card Reader 0',
      card: const SimCardInfo(
        readerName: 'Alcorlink USB Smart Card Reader 0',
        imsi: '262022616412207',
        iccid: '89492026256017416174',
        spn: 'Vodafone.de',
        msisdn: '+491721234567',
        smsc: '+491722270333',
        plmn: '26202',
        mcc: '262',
        mnc: '02',
        atr: '3B9F96801FC78031E073FE2115576573746B2E6D65C1',
        isEuicc: true,
        eid: '89049032000001000000222740368597',
      ),
      chip: const EuiccChipInfo(
        eid: '89049032000001000000222740368597',
        isdrAid: 'A0000005591010FFFFFFFF8900000100',
        firmwareVer: '1.0.0',
        profileVersion: '2.2.0',
        freeNvramBytes: 112468,
        installedApps: 0,
      ),
      profileList: const [
        EsimProfile(iccid: '89853000000000006824', isdpAid: 'A0000005591010', state: 'disabled', profileClass: 'operational', nickname: '', provider: 'CTM', name: 'CTM_1.0.5'),
        EsimProfile(iccid: '89492026256017416174', isdpAid: 'A0000005591010', state: 'enabled', profileClass: 'operational', nickname: '', provider: 'Vodafone DE', name: 'Vodafone eSIM'),
      ],
      preset: const CarrierPreset(
        id: 'vodafone_de',
        plmn: '26202',
        name: 'Vodafone DE',
        country: 'DE',
        epdg: 'epdg.epc.mnc002.mcc262.pub.3gppnetwork.org',
        epdgIps: [],
        ipType: 'ipv4v6',
        imsDomain: 'ims.mnc002.mcc262.3gppnetwork.org',
        maxUdpBytes: 1300,
        raw: {},
      ),
    );

    await tester.pumpWidget(SimerApp(skipInit: true, controller: ctrl));
    await tester.pump(const Duration(milliseconds: 120));

    expect(find.text('Simer'), findsWidgets);
    expect(find.text('Wi-Fi 通话'), findsOneWidget);
    expect(find.text('eSIM 配置文件'), findsOneWidget);

    await tester.tap(find.text('深色'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(ctrl.darkMode, isTrue);

    await tester.tap(find.text('浅色'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(ctrl.darkMode, isFalse);
  });

  testWidgets('SimerApp adapts cleanly to compact portrait (440x860) without overflow', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(440, 860);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const SimerApp(skipInit: true));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('选择读卡器与卡源'), findsOneWidget);
  });
}
